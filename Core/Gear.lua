local _, CC = ...

-- which inventory slots an item would replace
local SLOTS = {
    INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_BODY = { 4 },
    INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 }, INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 },
    INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 }, INVTYPE_FINGER = { 11, 12 },
    INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 }, INVTYPE_WEAPON = { 16, 17 },
    INVTYPE_2HWEAPON = { 16 }, INVTYPE_WEAPONMAINHAND = { 16 }, INVTYPE_WEAPONOFFHAND = { 17 },
    INVTYPE_SHIELD = { 17 }, INVTYPE_HOLDABLE = { 17 }, INVTYPE_RANGED = { 18 }, INVTYPE_RANGEDRIGHT = { 18 },
    INVTYPE_THROWN = { 18 }, INVTYPE_RELIC = { 18 }, INVTYPE_TABARD = { 19 },
}
CC.SLOTS = SLOTS

local getInfo = GetItemInfo or (C_Item and C_Item.GetItemInfo)

-- name, quality, ilvl, equipLoc, icon (nil while the game has not cached the item)
function CC.ItemInfo(link)
    if not link or not getInfo then return nil end
    local name, _, quality, ilvl, _, _, _, _, equipLoc, icon = getInfo(link)
    if not name then return nil end
    if GetDetailedItemLevelInfo then
        local ok, eff = pcall(GetDetailedItemLevelInfo, link)
        if ok and eff and eff > 0 then ilvl = eff end
    end
    return name, quality, ilvl or 0, equipLoc or "", icon
end

function CC.ItemIcon(link)
    local icon = select(5, CC.ItemInfo(link))
    if icon then return icon end
    if GetItemIcon and CC.ItemID(link) then return GetItemIcon(CC.ItemID(link)) end
    return 134400
end

-- run fn once the item is cached (fires at once if it already is)
local waiting = {}
function CC.WhenLoaded(link, fn)
    if CC.ItemInfo(link) then fn(); return end
    local id = CC.ItemID(link)
    if not id then fn(); return end
    waiting[id] = waiting[id] or {}
    table.insert(waiting[id], fn)
    if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
    -- if the event never comes, try again anyway
    C_Timer.After(3, function()
        local list = waiting[id]
        if not list then return end
        waiting[id] = nil
        for _, f in ipairs(list) do pcall(f) end
    end)
end
local ev = CreateFrame("Frame")
ev:RegisterEvent("GET_ITEM_INFO_RECEIVED")
ev:SetScript("OnEvent", function(_, _, id)
    local list = waiting[id]
    if not list then return end
    waiting[id] = nil
    for _, f in ipairs(list) do pcall(f) end
end)

function CC.SlotName(equipLoc)
    if not equipLoc or equipLoc == "" then return "No slot" end
    return _G[equipLoc] or equipLoc
end

-- is the item on this character's FojjiCore BiS list?
function CC.OnMyBiS(link)
    local F = CC.Fojji()
    local DJ = F and F.DJ
    local G = DJ and DJ.Gear
    if not (G and G.HasItem) then return nil end
    local ok, has = pcall(G.HasItem, CC.ItemID(link))
    if ok then return has and true or false end
end

-- 0..100: how much of the BiS list is done
function CC.MyBiSProgress()
    local F = CC.Fojji()
    local DJ = F and F.DJ
    local G = DJ and DJ.Gear
    if not (G and G.Progress) then return nil end
    local ok, done, total = pcall(G.Progress)
    if ok and total and total > 0 then return math.floor(done / total * 100 + 0.5) end
end

-- what this character has in the slots the item would go into, for the council
-- { e = { link, link }, d = ilvl gain over the weaker one, b = BiS?, l = item ilvl }
function CC.MyGearFor(link)
    local _, _, ilvl, equipLoc = CC.ItemInfo(link)
    local out = { e = {}, b = CC.OnMyBiS(link) }
    if not ilvl then return out end
    out.l = ilvl
    local slots = SLOTS[equipLoc]
    if not slots then return out end
    local lowest
    for _, s in ipairs(slots) do
        local have = GetInventoryItemLink("player", s)
        if have then
            out.e[#out.e + 1] = have
            local _, _, hl = CC.ItemInfo(have)
            if hl and (not lowest or hl < lowest) then lowest = hl end
        else
            lowest = 0
        end
    end
    if lowest then out.d = ilvl - lowest end
    return out
end
