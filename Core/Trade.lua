local _, CC = ...

-- Trade timers: awarded items that still need a trade, with the time left on their trade window.
-- The item goes into the trade window by itself when you open a trade with the winner.
local T = {}
CC.Trade = T

-- "You may trade this item ... for the next %s." -> a pattern that captures the time
local TRADE_PAT
do
    local g = BIND_TRADE_TIME_REMAINING or "You may trade this item with players that were also eligible to loot this item for the next %s."
    TRADE_PAT = "^" .. g:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%s", "(.+)") .. "$"
end
local function seconds(text)
    local h = tonumber(text:match("(%d+)%s*[Hh]")) or 0
    local m = tonumber(text:match("(%d+)%s*[Mm]")) or 0
    if h == 0 and m == 0 then return nil end
    return h * 3600 + m * 60
end

local function container()
    local C = C_Container
    return (C and C.GetContainerNumSlots) or GetContainerNumSlots, (C and C.GetContainerItemLink) or GetContainerItemLink,
        (C and C.PickupContainerItem) or PickupContainerItem
end

-- where an item is in your bags, and its trade time if it has one
function T.Find(link)
    local numSlots, getLink = container()
    if not (numSlots and getLink) then return nil end
    local id = CC.ItemID(link)
    local best
    for bag = 0, 4 do
        for slot = 1, (numSlots(bag) or 0) do
            local l = getLink(bag, slot)
            if l and CC.ItemID(l) == id then
                local left
                for _, x in ipairs(CC.ScanBag(bag, slot)) do
                    local t = x.text:match(TRADE_PAT)
                    if t then left = seconds(t) end
                end
                if left and (not best or not best.left or left < best.left) then best = { bag = bag, slot = slot, left = left }
                elseif not best then best = { bag = bag, slot = slot, left = left } end
            end
        end
    end
    return best
end

-- the list, with time left (seconds, or nil when unknown)
function T.List()
    local out = {}
    for i, e in ipairs(CC.toTrade) do
        local left = e.until_ and (e.until_ - time()) or nil
        out[#out + 1] = { i = i, link = e.link, who = e.who, left = left, inBags = e.inBags }
    end
    table.sort(out, function(a, b) return (a.left or 1e9) < (b.left or 1e9) end)
    return out
end

function T.Summary()
    local l = T.List()
    if #l == 0 then return nil end
    local first = l[1]
    local left = first.left and (first.left > 0 and (("%d:%02d left"):format(math.floor(first.left / 3600), math.floor(first.left % 3600 / 60))) or "expired") or ""
    return ("%s for %s%s%s"):format(CC.ItemName(first.link), first.who, left ~= "" and ("  ·  " .. left) or "", #l > 1 and ("  (+" .. (#l - 1) .. ")") or ""), first.left
end

-- every 30 seconds: read the bags, drop what was traded, warn before a window closes
local function update()
    local keep = {}
    for _, e in ipairs(CC.toTrade) do
        local where = T.Find(e.link)
        e.inBags = where ~= nil
        if where and where.left then e.until_ = time() + where.left end
        e.until_ = e.until_ or ((e.t or time()) + 2 * 3600)
        local left = e.until_ - time()
        local gone = not where and time() - (e.t or 0) > 120   -- not in the bags any more: traded
        if not gone and left > -300 then
            keep[#keep + 1] = e
            if left <= 20 * 60 and not e.warned20 then
                e.warned20 = true
                CC.Print(("|cffe6b84f%d minutes left|r to trade %s to %s."):format(math.max(0, math.floor(left / 60)), e.link, e.who))
                if PlaySound and SOUNDKIT and SOUNDKIT.RAID_WARNING then pcall(PlaySound, SOUNDKIT.RAID_WARNING) end
            elseif left <= 5 * 60 and not e.warned5 then
                e.warned5 = true
                CC.Print(("|cffff8f80%d minutes left|r to trade %s to %s!"):format(math.max(0, math.floor(left / 60)), e.link, e.who))
            end
        end
    end
    CC.toTrade = keep
    CC:Fire("TRADE")
end
T.Update = update
local function tick() update(); C_Timer.After(30, tick) end
CC:On("LOGIN", function() C_Timer.After(10, tick) end)

-- open a trade with the winner: their items go in by themselves
local ev = CreateFrame("Frame")
ev:RegisterEvent("TRADE_SHOW")
ev:RegisterEvent("BAG_UPDATE_DELAYED")
ev:SetScript("OnEvent", function(_, event)
    if event == "BAG_UPDATE_DELAYED" then
        if #CC.toTrade > 0 then C_Timer.After(1, update) end
        return
    end
    local who = CC.Short(UnitName("NPC"))
    if not who then return end
    local mine = {}
    for _, e in ipairs(CC.toTrade) do if e.who == who then mine[#mine + 1] = e end end
    if #mine == 0 then return end
    if CC.DB().autoTrade == false then
        for _, e in ipairs(mine) do CC.Print(("Council award: put %s in this trade for %s."):format(e.link, who)) end
        return
    end
    local _, _, pickup = container()
    local slotNum = 1
    for _, e in ipairs(mine) do
        local where = T.Find(e.link)
        while slotNum <= 6 and GetTradePlayerItemLink and GetTradePlayerItemLink(slotNum) do slotNum = slotNum + 1 end
        if where and pickup and ClickTradeButton and slotNum <= 6 then
            ClearCursor()
            pickup(where.bag, where.slot)
            ClickTradeButton(slotNum)
            slotNum = slotNum + 1
            CC.Print(("Put %s in the trade for %s."):format(e.link, who))
        else
            CC.Print(("Council award: put %s in this trade for %s."):format(e.link, who))
        end
    end
end)

function T.Remove(i) table.remove(CC.toTrade, i); CC:Fire("TRADE") end
