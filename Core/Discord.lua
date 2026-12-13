local _, CC = ...
local L = CC.Ledger

-- Discord export: ready-made posts (Discord markdown) for standings, tonight's awards and sign-ups.
local DC = {}
CC.Discord = DC

local function plain(link)
    if not link then return "?" end
    return link:match("%[(.-)%]") or (link:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end
DC.Plain = plain
local function pad(s, n) s = tostring(s); if #s >= n then return s:sub(1, n) end return s .. string.rep(" ", n - #s) end
local function lpad(s, n) s = tostring(s); if #s >= n then return s end return string.rep(" ", n - #s) .. s end
local function num(v) return (math.floor(v * 10 + 0.5) / 10 == math.floor(v)) and tostring(math.floor(v)) or ("%.1f"):format(v) end
local function guild() return GetGuildInfo and GetGuildInfo("player") or nil end

-- the points the guild uses: "dkp" or "epgp"
function DC.Mode()
    local sys = CC.DB().system
    if sys == "epgp" then return "epgp" end
    if sys == "hybrid" then return (CC.Points.Rules().hybridPoints == "dkp") and "dkp" or "epgp" end
    return "dkp"
end

function DC.Standings(mode, limit)
    mode = mode or DC.Mode()
    limit = limit or 40
    local st = L.State()
    local base = L.Settings().baseGP or 0
    local rows = {}
    for n in pairs(st.names) do
        if not st.mains[n] then
            local ep, gp = st.ep[n] or 0, (st.gp[n] or 0) + base
            rows[#rows + 1] = { n = n, dkp = st.dkp[n] or 0, ep = ep, gp = gp, pr = gp > 0 and ep / gp or 0 }
        end
    end
    table.sort(rows, function(a, b)
        local x, y = mode == "dkp" and a.dkp or a.pr, mode == "dkp" and b.dkp or b.pr
        if x ~= y then return x > y end
        return a.n < b.n
    end)
    local out = { ("**%s standings** · %s"):format(mode == "dkp" and "DKP" or "EP/GP", date("%d %b %Y")) }
    if guild() then out[1] = out[1] .. " · " .. guild() end
    out[#out + 1] = "```"
    if mode == "dkp" then
        out[#out + 1] = pad("#", 4) .. pad("Player", 14) .. lpad("DKP", 8)
        for i, r in ipairs(rows) do
            if i > limit then break end
            out[#out + 1] = pad(i, 4) .. pad(r.n, 14) .. lpad(num(r.dkp), 8)
        end
    else
        out[#out + 1] = pad("#", 4) .. pad("Player", 14) .. lpad("EP", 7) .. lpad("GP", 7) .. lpad("PR", 7)
        for i, r in ipairs(rows) do
            if i > limit then break end
            out[#out + 1] = pad(i, 4) .. pad(r.n, 14) .. lpad(num(r.ep), 7) .. lpad(num(r.gp), 7) .. lpad(("%.2f"):format(r.pr), 7)
        end
    end
    if #rows == 0 then out[#out + 1] = "(nobody has points yet)" end
    out[#out + 1] = "```"
    if #rows > limit then out[#out + 1] = ("_%d more not shown_"):format(#rows - limit) end
    return table.concat(out, "\n")
end

-- awards from the last `hours` hours, grouped by boss
function DC.Awards(hours)
    local cutoff = time() - (hours or 12) * 3600
    local byBoss, order = {}, {}
    local zone
    for _, e in ipairs(CC.History()) do
        if (e.t or 0) >= cutoff then
            local b = e.b or "Trash"
            if not byBoss[b] then byBoss[b] = {}; order[#order + 1] = { b = b, t = e.t } end
            table.insert(byBoss[b], e)
            zone = zone or e.z
        end
    end
    if #order == 0 then return "No loot was awarded in the last " .. (hours or 12) .. " hours." end
    table.sort(order, function(a, b) return a.t < b.t end)
    local out = { ("**Loot · %s%s**"):format(zone and (zone .. " · ") or "", date("%a %d %b")) }
    local n = 0
    for _, o in ipairs(order) do
        out[#out + 1] = ""
        out[#out + 1] = "__" .. o.b .. "__"
        local list = byBoss[o.b]
        table.sort(list, function(a, b) return a.t < b.t end)
        for _, e in ipairs(list) do
            n = n + 1
            local cost = (e.p and e.p > 0) and (" · " .. num(e.p) .. " " .. (e.cu == "gp" and "GP" or "DKP")) or ""
            local how = e.rl and e.rl ~= "" and (" (" .. e.rl .. ")") or ""
            out[#out + 1] = ("• **%s** › %s%s%s"):format(plain(e.l), e.w or "?", how, cost)
        end
    end
    out[#out + 1] = ""
    out[#out + 1] = ("_%d item%s awarded with Coconomics_"):format(n, n == 1 and "" or "s")
    return table.concat(out, "\n")
end

function DC.SignUps(id)
    local SU = CC.SignUps
    local e = SU.Get(id)
    if not e then return "No raid night selected." end
    local out = { ("**%s** · %s"):format(e.title, date("%A %d %B, %H:%M", e.t)) }
    local rc, tg = SU.RoleCounts(e), SU.Targets(e)
    local comp = {}
    for _, r in ipairs(SU.ROLES) do comp[#comp + 1] = ("%s %d/%d"):format(r.plural, rc[r.key], tg[r.key] or 0) end
    out[#out + 1] = table.concat(comp, " · ")
    for _, s in ipairs(SU.STATUS) do
        local names = SU.Names(e, s.key)
        if #names > 0 then
            out[#out + 1] = ""
            out[#out + 1] = ("__%s (%d)__"):format(s.label, #names)
            if s.key == "coming" or s.key == "late" then
                for _, r in ipairs(SU.ROLES) do
                    local list = {}
                    for _, d in ipairs(names) do if d.role == r.key then list[#list + 1] = d.name end end
                    if #list > 0 then out[#out + 1] = ("%s: %s"):format(r.plural, table.concat(list, ", ")) end
                end
            else
                local list = {}
                for _, d in ipairs(names) do list[#list + 1] = d.name end
                out[#out + 1] = table.concat(list, ", ")
            end
        end
    end
    out[#out + 1] = ""
    out[#out + 1] = "_Sign up in game with Coconomics, or whisper an officer: signup coming tank_"
    return table.concat(out, "\n")
end

local HINT = "Ctrl+C, then paste into Discord. It keeps the formatting."
function DC.ShowStandings(mode) CC.W.CopyBox("Standings for Discord", DC.Standings(mode), HINT) end
function DC.ShowAwards(hours) CC.W.CopyBox("Tonight's loot for Discord", DC.Awards(hours), HINT) end
function DC.ShowSignUps(id) CC.W.CopyBox("Sign-ups for Discord", DC.SignUps(id), HINT) end
