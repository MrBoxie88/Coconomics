local _, CC = ...

-- Reading item tooltips: "can I use this?" and "how long can this still be traded?"
local tip = CreateFrame("GameTooltip", "CoconomicsScanTip", nil, "GameTooltipTemplate")
if tip.SetOwner then tip:SetOwner(WorldFrame or UIParent, "ANCHOR_NONE") end

-- every line of a tooltip: { text, r, g, b }
local function lines()
    local out = {}
    local n = tip.NumLines and tip:NumLines() or 0
    for i = 1, n or 0 do
        for _, side in ipairs({ "Left", "Right" }) do
            local fs = _G["CoconomicsScanTipText" .. side .. i]
            local text = fs and fs.GetText and fs:GetText()
            if text and text ~= "" then
                local r, g, b = fs:GetTextColor()
                out[#out + 1] = { text = text, r = r or 1, g = g or 1, b = b or 1 }
            end
        end
    end
    return out
end

function CC.ScanLink(link)
    if not (link and tip.SetHyperlink) then return {} end
    if tip.SetOwner then tip:SetOwner(WorldFrame or UIParent, "ANCHOR_NONE") end
    tip:ClearLines()
    local ok = pcall(tip.SetHyperlink, tip, link)
    if not ok then return {} end
    return lines()
end
function CC.ScanBag(bag, slot)
    if not tip.SetBagItem then return {} end
    if tip.SetOwner then tip:SetOwner(WorldFrame or UIParent, "ANCHOR_NONE") end
    tip:ClearLines()
    local ok = pcall(tip.SetBagItem, tip, bag, slot)
    if not ok then return {} end
    return lines()
end

-- false when the tooltip has red text (wrong armour, weapon, class or level); nil when unknown
function CC.CanUse(link)
    local l = CC.ScanLink(link)
    if #l == 0 then return nil end
    for i = 2, #l do
        local x = l[i]
        if x.r > 0.95 and x.g < 0.2 and x.b < 0.2 then return false, x.text end
    end
    return true
end

------------------------------------------------------------------------
-- auto-pass: items you can't use are passed for you when the popup arrives
------------------------------------------------------------------------
CC:On("SESSION", function()
    local s = CC.session
    if not s or s.closed or CC.DB().autoPass == false then return end
    for i, it in ipairs(s.items) do
        if not it.awarded and not CC:MyAnswer(i) then
            CC.WhenLoaded(it.link, function()
                local cur = CC.session
                if not (cur and cur.id == s.id) or CC:MyAnswer(i) then return end
                local ok, why = CC.CanUse(it.link)
                if ok == false then
                    CC:Answer(i, "PASS", "Can't use")
                    local a = CC:MyAnswer(i)
                    if a then a.auto = why or "Can't use" end
                    CC:Fire("MINE", i)
                end
            end)
        end
    end
end)
