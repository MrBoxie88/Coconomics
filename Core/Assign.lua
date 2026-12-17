local _, CC = ...
local L = CC.Ledger

-- Boss assignments: one text per boss, a line per job ("Main tank: Thorgrim"), sent to the raid.
local AS = {}
CC.Assign = AS

function AS.Data()
    local d = CC.DB()
    d.assign = d.assign or {}
    local key = (GetGuildInfo and GetGuildInfo("player") or "none") .. "-" .. (GetRealmName and GetRealmName() or "?")
    d.assign[key] = d.assign[key] or {}
    return d.assign[key]
end
function AS.Get(boss) return AS.Data()[boss] or "" end
function AS.Set(boss, text)
    text = (text or ""):gsub("\r", "")
    AS.Data()[boss] = CC.Trim(text) ~= "" and text:sub(1, 2000) or nil
    CC:Fire("ASSIGN")
end

-- "Job: name, name" lines; names are matched against the raid (case doesn't matter)
function AS.Parse(text)
    local out = {}
    local raid = {}
    for _, u in ipairs(CC.GroupUnits()) do
        local n = CC.Short(UnitName(u))
        if n then raid[n:lower()] = n end
    end
    for line in (text or ""):gmatch("[^\n]+") do
        line = CC.Trim(line)
        local job, rest = line:match("^(.-)%s*[:=]%s*(.+)$")
        if job and job ~= "" then
            local names = {}
            for w in rest:gmatch("[^,%s/&+]+") do
                local n = raid[w:lower()] or (w:match("^%u") and w) or nil
                if n then names[#names + 1] = n end
            end
            out[#out + 1] = { job = job, names = names, line = line }
        elseif line ~= "" then
            out[#out + 1] = { job = nil, names = {}, line = line }
        end
    end
    return out
end

-- every job a player has on a boss
function AS.JobsFor(boss, name)
    local jobs = {}
    for _, x in ipairs(AS.Parse(AS.Get(boss))) do
        for _, n in ipairs(x.names) do if n:lower() == name:lower() and x.job then jobs[#jobs + 1] = x.job end end
    end
    return jobs
end

local function can() return CC.CanLead() or L.CanEdit() end
AS.Can = can

-- raid chat (the first line as a raid warning), and the addon message for Zugnomics users
function AS.Post(boss)
    if not can() then CC.Print("Only the raid leader, an assistant or an officer can post assignments."); return end
    local ch = CC.GroupChannel()
    if not ch then CC.Print("Join a group first."); return end
    local lines = AS.Parse(AS.Get(boss))
    if #lines == 0 then CC.Print("No assignments written for " .. boss .. "."); return end
    local warn = ch == "RAID" and ((UnitIsGroupLeader and UnitIsGroupLeader("player")) or (UnitIsGroupAssistant and UnitIsGroupAssistant("player")))
    pcall(SendChatMessage, "Assignments · " .. boss, warn and "RAID_WARNING" or ch)
    for k, x in ipairs(lines) do
        C_Timer.After(k * 0.25, function() pcall(SendChatMessage, x.line:sub(1, 250), ch) end)
    end
    CC.SendGroup("AN", { b = boss, t = AS.Get(boss) })
    CC.RaidNight.Note("asg", boss)
end

-- a whisper to each assigned player with just their jobs
function AS.WhisperJobs(boss)
    if not can() then return end
    local per = {}
    for _, x in ipairs(AS.Parse(AS.Get(boss))) do
        for _, n in ipairs(x.names) do
            if x.job and n ~= CC.Me() then per[n] = per[n] or {}; table.insert(per[n], x.job) end
        end
    end
    local k = 0
    for n, jobs in pairs(per) do
        k = k + 1
        C_Timer.After(k * 0.3, function() pcall(SendChatMessage, ("[Zugnomics] %s: %s"):format(boss, table.concat(jobs, ", ")), "WHISPER", nil, n) end)
    end
    CC.Print(("Whispered %d player%s their jobs for %s."):format(k, k == 1 and "" or "s", boss))
end

-- raiders with Zugnomics: a line in chat with their own jobs
CC:On("COMM", function(kind, d, who)
    if kind ~= "AN" or type(d.b) ~= "string" or type(d.t) ~= "string" then return end
    if not (CC.CanLead(who) or L.IsOfficer(who)) then return end
    if who ~= CC.Me() then AS.Data()[d.b] = d.t:sub(1, 2000) end
    local jobs = AS.JobsFor(d.b, CC.Me())
    if #jobs > 0 then
        CC.Print(("|cfff4a259%s|r · your job: |cff5fd3c2%s|r"):format(d.b, table.concat(jobs, ", ")))
        if RaidNotice_AddMessage and RaidWarningFrame and ChatTypeInfo then
            pcall(RaidNotice_AddMessage, RaidWarningFrame, d.b .. ": " .. table.concat(jobs, ", "), ChatTypeInfo.RAID_WARNING)
        end
    end
    CC:Fire("ASSIGN")
end)
