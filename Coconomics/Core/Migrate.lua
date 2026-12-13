local _, CC = ...

-- One time: bring over awards and settings from FojjiCore's loot council module.
CC:On("LOGIN", function()
    local d = CC.DB()
    if d.migrated then return end
    local old = FojjiCoreDB and FojjiCoreDB.lootCouncil
    if type(old) ~= "table" then return end
    d.migrated = time()
    local have = {}
    for _, e in ipairs(d.history) do if e.k then have[e.k] = true end end
    local n = 0
    for _, e in ipairs(old.history or {}) do
        if type(e) == "table" and e.k and not have[e.k] then
            local copy = {}
            for k, v in pairs(e) do copy[k] = v end
            d.history[#d.history + 1] = copy
            have[e.k] = true
            n = n + 1
        end
    end
    table.sort(d.history, function(a, b) return (a.t or 0) > (b.t or 0) end)
    for _, key in ipairs({ "minQuality", "timeout", "autoOpen", "announce", "anonymous", "passOnTimeout" }) do
        if old[key] ~= nil then d[key] = old[key] end
    end
    if type(old.council) == "table" then
        d.council.maxRank = old.council.maxRank or d.council.maxRank
        d.council.names = old.council.names or d.council.names
    end
    CC.Print(("Brought over %d award%s and your settings from FojjiCore's loot council. You can disable FojjiCore_LootCouncil now."):format(n, n == 1 and "" or "s"))
    CC:Fire("HISTORY")
end)
