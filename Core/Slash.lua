local _, CC = ...

SLASH_ZUGNOMICS1 = "/zugnomics"
SLASH_ZUGNOMICS2 = "/zug"
SlashCmdList.ZUGNOMICS = function(msg)
    if CC.dormant then
        if StaticPopup_Show then StaticPopup_Show("ZUGNOMICS_TAKEOVER") end
        print("Zugnomics: /reload to finish moving from Coconomics.")
        return
    end
    msg = CC.Trim(msg or "")
    local cmd, rest = msg:match("^(%S*)%s*(.-)$")
    cmd = (cmd or ""):lower()
    if cmd == "" then
        CC.Toggle()
    elseif cmd == "test" then
        CC:StartTest()
    elseif cmd == "add" then
        local links = {}
        for link in rest:gmatch("|c%x+|Hitem:.-|h.-|h|r") do links[#links + 1] = link end
        if #links == 0 then CC.Print("Usage: /zug add [item] [item] ... (shift-click items into the line)") else CC:AddItems(links) end
    elseif cmd == "popup" then
        CC.ShowPopup()
    elseif cmd == "end" then
        CC:EndSession()
    elseif cmd == "history" then
        CC.Open("history")
    elseif cmd == "settings" or cmd == "config" then
        CC.Open("settings")
    elseif cmd == "sync" then
        CC:RequestHistory(rest)
    elseif cmd == "import" then
        CC.OpenImport("csv")
    elseif cmd == "backup" then
        CC.OpenImport("backup")
    elseif cmd == "whoami" or cmd == "rank" then
        local L = CC.Ledger
        local _, rankName, rankIndex = GetGuildInfo and GetGuildInfo("player")
        CC.Print(("Guild rank: %s (index %s) · officer ranks: 0-%d · guild master: %s"):format(tostring(rankName), tostring(rankIndex),
            CC.GuildSystem.OfficerRank() or L.Settings().officerRank or 1, tostring(CC.GuildSystem.AmGM())))
        local adm = CC.GuildSystem.Admins()
        if #adm > 0 then CC.Print("Also officers: " .. table.concat(adm, ", ")) end
        CC.Print(("Officer: %s · can edit: %s · loot system locked: %s · system: %s%s"):format(tostring(L.IsOfficer()), tostring(L.CanEdit()),
            tostring(CC.GuildSystem.Locked()), tostring(CC.DB().system), CC.GuildSystem.Testing() and " (testing)" or ""))
    elseif cmd == "testsystem" or cmd == "testsys" then
        local want = CC.Trim(rest or ""):lower()
        local alias = { council = "council", lc = "council", dkp = "dkp", epgp = "epgp", ["ep/gp"] = "epgp", hybrid = "hybrid", sr = "sr", softres = "sr", reserve = "sr" }
        if want == "off" or want == "guild" then
            CC.GuildSystem.SetTest(nil)
            CC.Print("Test system off. Back to your guild's: " .. ((CC.SYSTEMS[CC.DB().system] or {})[1] or CC.DB().system) .. ".")
        elseif alias[want] then
            CC.GuildSystem.SetTest(alias[want])
            CC.Print(("Testing |cffb48cf0%s|r on your client only (nothing is sent to the guild). /zug test runs a practice session. /zug testsystem off goes back."):format(CC.SYSTEMS[alias[want]][1]))
        else
            CC.Print("/zug testsystem council | dkp | epgp | hybrid | sr | off" .. (CC.GuildSystem.Testing() and (" · now testing " .. CC.GuildSystem.Testing()) or ""))
        end
    elseif cmd == "check" or cmd == "buffs" then
        CC.OpenCheck("buffs")
    elseif cmd == "version" or cmd == "versions" then
        local l = CC.Version.Latest()
        CC.Print(("You have Zugnomics %s. %s"):format(CC.VERSION, l and ("|cffe6b84f%s is out|r: /zug update for the links."):format(l.v) or "That's the newest anyone in your guild runs."))
        CC.OpenCheck("versions")
    elseif cmd == "update" or cmd == "download" then
        CC.Version.ShowUpdate()
    elseif cmd == "report" and rest:lower() == "discord" then
        CC.Report.Queue(12)
    elseif cmd == "report" then
        CC.Report.Show(tonumber(rest) or 12)
    elseif cmd == "roster" then
        CC.Open("roster")
    elseif cmd == "signups" or cmd == "signup" or cmd == "calendar" then
        if rest:lower() == "remind" then
            local d = CC.DB()
            d.suRemind = d.suRemind == false and true or false
            CC.Print(d.suRemind and "You'll be asked about unanswered raids when you log in." or "You won't be asked about unanswered raids at login.")
        else
            CC.OpenSignup(CC.SignUps.Next() and CC.SignUps.Next().id)
        end
    elseif cmd == "plan" or cmd == "loot" then
        if rest ~= "" then CC.PlanSearch(rest) else CC.Open("plan") end
    elseif cmd == "me" or cmd == "stats" then
        CC.Open("stats")
    elseif cmd == "sr" then
        local any = false
        for id in rest:gmatch("item:(%d+)") do CC.Reserve.Reserve(tonumber(id)); any = true end
        if not any then CC.Open("plan") end
    elseif cmd == "wish" then
        local any = false
        for id in rest:gmatch("item:(%d+)") do CC.Plans.WishAdd(tonumber(id)); any = true end
        if not any then CC.Open("stats") end
    elseif cmd == "trade" then
        local l = CC.Trade.List()
        if #l == 0 then CC.Print("Nothing to trade.") end
        for _, e in ipairs(l) do CC.Print(("%s for %s%s"):format(e.link, e.who, e.left and (" · " .. math.max(0, math.floor(e.left / 60)) .. " min left") or "")) end
    elseif cmd == "officer" or cmd == "officers" then
        local GS = CC.GuildSystem
        local op, who = rest:match("^(%a+)%s+(.-)%s*$")
        op = op and op:lower()
        if op == "add" or op == "remove" then
            local list, out, found = GS.Admins(), {}, false
            for _, n in ipairs(list) do if n:lower() == who:lower() then found = true else out[#out + 1] = n end end
            if op == "add" then out[#out + 1] = who end
            if op == "remove" and not found then CC.Print(who .. " isn't on the list."); return end
            if GS.SetOfficers(GS.OfficerRank() or CC.Ledger.Settings().officerRank or 1, out) then
                CC.Print(op == "add" and (who .. " is now an officer in Zugnomics.") or (who .. " is no longer an officer in Zugnomics."))
            end
        else
            local adm = GS.Admins()
            CC.Print(("Officers: %s and up%s. Guild master: /zug officer add Name, /zug officer remove Name."):format(
                CC.RankName(GS.OfficerRank() or CC.Ledger.Settings().officerRank or 1), #adm > 0 and (", plus " .. table.concat(adm, ", ")) or ""))
        end
    elseif cmd == "raidhelper" or cmd == "rh" then
        CC.Print(CC.RaidHelper.Status() .. ".")
        CC.RaidHelper.Import()
    elseif cmd == "setup" or cmd == "wizard" then
        CC.OpenWizard()
    elseif cmd == "assign" or cmd == "assignments" then
        CC.OpenAssign(rest ~= "" and rest or nil)
    elseif cmd == "gear" then
        CC.OpenCheck("gear")
    elseif cmd == "comm" then
        CC.CommCheck()
    elseif cmd == "dump" then
        CC.Dump()
    elseif cmd == "bench" then
        CC.OpenBench()
    elseif cmd == "kill" then
        if rest == "" then CC.Print("/zug kill <boss name> saves a boss kill the addon missed.")
        elseif not CC.Ledger.CanEdit() then CC.Print("Only officers can save boss kills.")
        else CC.RaidNight.BossKill(rest, true) end
    elseif cmd == "invite" or cmd == "inv" then
        local SU = CC.SignUps
        local nxt
        for _, e in ipairs(SU.List()) do if not e.past and (not nxt or e.t < nxt.t) then nxt = e end end
        if not nxt then for _, e in ipairs(SU.List()) do if not nxt or e.t > nxt.t then nxt = e end end end
        if nxt then CC.Invite.SignUps(nxt.id, rest:lower() == "bench") else CC.Print("No raid night posted to invite from.") end
    elseif cmd == "discord" then
        local what = rest:lower()
        if what == "loot" or what == "awards" then CC.Discord.ShowAwards(12)
        elseif what == "signups" then
            local SU = CC.SignUps
            local l = SU.List()
            if l[1] then CC.Discord.ShowSignUps(l[1].id) else CC.Print("No raid nights posted.") end
        else CC.Discord.ShowStandings() end
    elseif cmd == "decay" then
        local WK = CC.Weekly
        if rest:lower() == "now" then WK.Run(true)
        else
            local s = WK.Settings()
            CC.Print(("Weekly decay: %s · reset %s %02d:00 · next %s · done this week: %s · /zug decay now to run it"):format(
                s.autoDecay and "on" or "off", WK.DAYS[s.resetDay], s.resetHour, date("%a %d %b %H:%M", WK.NextReset()),
                tostring(WK.Currency() and WK.DoneThisWeek(WK.Currency()) or false)))
        end
    elseif cmd == "minimap" then
        local d = CC.DB()
        d.minimap.hide = not d.minimap.hide
        CC.UpdateMinimap()
    else
        CC.Print("/zug · /zug test · /zug add [item] · /zug popup · /zug end · /zug history · /zug settings · /zug sync <name> · /zug import · /zug backup · /zug minimap · /zug check · /zug version · /zug report · /zug roster · /zug signups [remind] · /zug plan [search] · /zug me · /zug sr [item] · /zug wish [item] · /zug trade · /zug testsystem [system] · /zug update · /zug officer [add|remove Name] · /zug raidhelper · /zug setup · /zug assign · /zug bench · /zug kill <boss> · /zug gear · /zug invite [bench] · /zug discord [standings|loot|signups] · /zug decay [now]")
    end
end
