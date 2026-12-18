local _, CC = ...
local L = CC.Ledger

-- Raid-Helper events from Discord, brought in by the Zugnomics bot (it runs on an officer's PC).
-- It writes ZugnomicsRaidHelper into Sync/RaidHelper.lua; we read it at login and on /reload.
-- An officer's client turns each event into a raid night and copies the sign-ups across, and
-- the guild gets them the usual way.
local RH = {}
CC.RaidHelper = RH

local VALID = { coming = true, late = true, tentative = true, bench = true, absent = true }
local ROLE = { tank = true, healer = true, dps = true }
local SIZES = { ["barrow deeps"] = 10, ["hyjal summit"] = 20, ["onyxia's lair"] = 40, ["onyxia"] = 40, ["ony"] = 40, ["hyjal"] = 20, ["bd"] = 10 }

local function sizeFor(title)
    local t = (title or ""):lower()
    for k, n in pairs(SIZES) do if t == k or t:find(k, 1, true) then return n end end
end

function RH.Data()
    local d = ZugnomicsRaidHelper
    if type(d) ~= "table" or type(d.events) ~= "table" or not tonumber(d.at) then return nil end
    return d
end

-- the raid night that holds this Raid-Helper event
local function nightFor(id)
    for _, e in pairs(CC.SignUps.Data()) do if e.rh == id and not e.del then return e end end
end

function RH.Import(quiet)
    local data = RH.Data()
    if not data then if not quiet then CC.Print("No Raid-Helper sync yet. Run the Zugnomics bot on your PC, then /reload.") end return 0 end
    if not L.CanEdit() then
        if not quiet then CC.Print("Raid-Helper events are brought in by an officer's client.") end
        return 0
    end
    local SU = CC.SignUps
    local nights, people = 0, 0
    -- nights posted in game that the Zugnomics bot has put on Discord: link them first, so the
    -- events below find them and don't make a second night
    if type(data.created) == "table" then
        for eid, rhid in pairs(data.created) do
            local e = type(eid) == "string" and SU.Get(eid)
            if e and not e.rh and type(rhid) == "string" then e.rh = rhid:sub(1, 40); SU.Edit(e.id, e.title, e.t, nil, e.sz) end
        end
    end
    -- events deleted in Discord
    if type(data.gone) == "table" then
        for _, rhid in ipairs(data.gone) do
            local e = nightFor(rhid)
            if e and e.t > time() then SU.Delete(e.id); CC.Print(("Raid-Helper: %s was deleted in Discord, so it's gone here too."):format(e.title)) end
        end
    end
    for _, ev in ipairs(data.events) do
        local id, t = type(ev.id) == "string" and ev.id:sub(1, 40), tonumber(ev.t)
        if id and t and t > time() - 12 * 3600 then
            local title = type(ev.title) == "string" and CC.Trim(ev.title):sub(1, 60) or "Raid"
            local e = nightFor(id)
            if not e then
                -- the size from the raid's name, else from the Discord channel it's in
                local sz = tonumber(ev.sz)
                e = SU.Post(title, t, nil, nil, sizeFor(title) or ((sz and sz >= 5 and sz <= 40) and sz or nil))
                if e then e.rh = id; SU.Edit(e.id, title, t, nil, e.sz); nights = nights + 1 end
            elseif e.t ~= t or e.title ~= title then
                SU.Edit(e.id, title, t, nil, e.sz)   -- moved or renamed in Discord
            end
            if e and type(ev.signups) == "table" then
                for _, s in ipairs(ev.signups) do
                    local name = type(s.n) == "string" and CC.Short(s.n) or nil
                    local status = VALID[s.s] and s.s or "coming"
                    if name and #name <= 40 then
                        local have = e.ans and e.ans[name]
                        -- an answer given in game after the Discord sign-up wins
                        -- (no time from Raid-Helper: the in-game answer always wins)
                        local rhAt = tonumber(s.at) or 0
                        local fromRH = have and have.n == "Raid-Helper"
                        local changed = not have or have.s ~= status or (ROLE[s.r] and have.ro ~= s.r)
                        if changed and (not have or fromRH or (have.t or 0) < rhAt) then
                            local class = type(s.c) == "string" and s.c or nil
                            if SU.AnswerFor(e.id, name, status, class, ROLE[s.r] and s.r or nil, "Raid-Helper") then people = people + 1 end
                        end
                    end
                end
            end
        end
    end
    CC.DB().rhImported = data.at
    if not quiet or nights > 0 or people > 0 then
        CC.Print(("Raid-Helper: %d new raid night%s, %d sign-up%s updated (synced %s)."):format(nights, nights == 1 and "" or "s", people, people == 1 and "" or "s", date("%H:%M", data.at)))
    end
    return nights + people
end

function RH.Status()
    local data = RH.Data()
    if not data then return "No Raid-Helper sync yet" end
    local n = 0
    for _ in ipairs(data.events) do n = n + 1 end
    return ("%d Raid-Helper event%s, synced %s"):format(n, n == 1 and "" or "s", CC.Ago and (date("%a %H:%M", data.at)) or "")
end

-- what the Zugnomics bot should do in Discord, saved with the addon's data on /reload and logout:
-- new nights I posted, and changes and deletes of nights that are on Discord
local function clean(s) return (tostring(s or ""):gsub("[%c]", " ")) end
function RH.Outbox()
    local out = {}
    if not (L.CanEdit() and RH.Data()) then return "" end
    local me = CC.Me()
    for id, e in pairs(CC.SignUps.Data()) do
        if e.del then
            if e.rh then out[#out + 1] = "D\t" .. clean(e.rh) end
        elseif e.t > time() - 3600 then
            if e.rh then
                out[#out + 1] = ("E\t%s\t%d\t%s"):format(clean(e.rh), e.t, clean(e.title))
            elseif e.o and CC.SameName(e.o, me) then
                local tg = CC.SignUps.Targets(e)
                -- invite time and note on the end: older bots just ignore them
                out[#out + 1] = ("N\t%s\t%d\t%d\t%s\t%d/%d/%d\t%d\t%s"):format(clean(id), e.t, CC.SignUps.Size(e), clean(e.title), tg.tank or 0, tg.healer or 0, tg.dps or 0,
                    tonumber(e.inv) or 0, clean(e.note))
            end
        end
    end
    table.sort(out)
    return table.concat(out, "\n")
end
local function saveOutbox() CC.DB().rhOutbox = RH.Outbox() end
CC:On("SIGNUPS", saveOutbox)

-- after login and every /reload, once the roster and sign-ups have caught up
CC:On("LOGIN", function()
    C_Timer.After(25, function() if RH.Data() then RH.Import(true) end; saveOutbox() end)
end)
