local _, CC = ...
local L = CC.Ledger

-- Weekly decay, run by itself on reset day. One officer writes it; everyone else sees it in the
-- synced ledger, so it's never taken twice in the same week.
local WK = {}
CC.Weekly = WK

function WK.Settings()
    local s = L.Settings()
    if s.autoDecay == nil then s.autoDecay = false end
    s.resetDay = s.resetDay or 3      -- 1 = Sunday ... 3 = Tuesday ... 7 = Saturday
    s.resetHour = s.resetHour or 9    -- local time
    return s
end
WK.DAYS = { "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday" }

-- the most recent reset (a time() value)
function WK.LastReset(now)
    local s = WK.Settings()
    now = now or time()
    local t = date("*t", now)
    local back = (t.wday - s.resetDay) % 7
    local r = time({ year = t.year, month = t.month, day = t.day - back, hour = s.resetHour, min = 0, sec = 0 })
    if r > now then r = r - 7 * 86400 end
    return r
end
function WK.NextReset() return WK.LastReset() + 7 * 86400 end

-- the currency the guild decays: dkp or epgp (nil for systems without points)
function WK.Currency()
    local sys = CC.DB().system
    if sys == "dkp" then return "dkp" end
    if sys == "epgp" then return "epgp" end
    if sys == "hybrid" then return CC.Points.Rules().hybridPoints == "dkp" and "dkp" or "epgp" end
end

-- has this week's decay been taken (by anyone)?
function WK.DoneThisWeek(cur)
    local since = WK.LastReset()
    local st = L.State()
    for _, e in ipairs(L.Sorted()) do
        if e.k == "decay" and e.t >= since and (not cur or e.c == cur) and not st.undone[e.id] then return true, e end
    end
    return false
end

function WK.Run(force)
    local s = WK.Settings()
    local cur = WK.Currency()
    local function why(m) if force then CC.Print(m) end; return false end
    if not cur then return why("Your loot system doesn't use points.") end
    if not L.CanEdit() then return why("Only officers can run decay.") end
    if not force and not s.autoDecay then return false end
    if WK.DoneThisWeek(cur) then return why("This week's decay has already been taken.") end
    local pct = cur == "dkp" and (s.dkpDecay or 10) or (s.epgpDecay or 10)
    if L.Decay(cur, pct, ("Weekly decay %d%%"):format(pct)) then
        CC.Print(("Weekly decay: %d%% taken off %s (reset day %s)."):format(pct, cur == "dkp" and "DKP" or "EP and GP", WK.DAYS[s.resetDay]))
        return true
    end
    return false
end

-- checked a while after login (so the ledger has synced first), then every hour.
-- Officers wait a random extra time and look again, so two of them don't both write it.
local function check()
    local s = WK.Settings()
    if not (s.autoDecay and L.CanEdit() and WK.Currency()) then return end
    if WK.DoneThisWeek(WK.Currency()) then return end
    C_Timer.After(math.random(20, 120), function() WK.Run() end)
end
local function tick() check(); C_Timer.After(3600, tick) end
CC:On("LOGIN", function() C_Timer.After(90, tick) end)
