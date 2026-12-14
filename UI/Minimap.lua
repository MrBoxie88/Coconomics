local _, CC = ...
local W = CC.W

-- A round minimap button with the logo. Drag it around the minimap's edge.
local btn

local function place()
    local a = math.rad(CC.DB().minimap.angle or 200)
    local r = (Minimap:GetWidth() / 2) + 4
    btn:ClearAllPoints()
    btn:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * r, math.sin(a) * r)
end

local function create()
    btn = CreateFrame("Button", "CoconomicsMinimapButton", Minimap)
    btn:SetSize(28, 28)
    btn:SetFrameStrata("MEDIUM")
    btn:SetFrameLevel(8)
    btn.bg = btn:CreateTexture(nil, "BACKGROUND")
    btn.bg:SetTexture(W.MEDIA .. "circle"); btn.bg:SetAllPoints(); btn.bg:SetVertexColor(W.Color("husk"))
    btn.ring = btn:CreateTexture(nil, "BORDER")
    btn.ring:SetTexture(W.MEDIA .. "ring"); btn.ring:SetAllPoints(); btn.ring:SetVertexColor(W.Color("lagoon"))
    btn.icon = btn:CreateTexture(nil, "ARTWORK")
    btn.icon:SetTexture(W.MEDIA .. "logo64"); btn.icon:SetPoint("TOPLEFT", 2, -2); btn.icon:SetPoint("BOTTOMRIGHT", -2, 2)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    btn:RegisterForDrag("LeftButton")
    btn:SetScript("OnClick", function(_, button)
        if button == "RightButton" then CC.ShowPopup() else CC.Toggle() end
    end)
    btn:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local px, py = GetCursorPosition()
            local s = Minimap:GetEffectiveScale()
            CC.DB().minimap.angle = math.deg(math.atan2(py / s - my, px / s - mx))
            place()
        end)
    end)
    btn:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    btn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("Coconomics", 0.96, 0.92, 0.86)
        local s = CC.session
        if s and not s.closed then GameTooltip:AddLine(("Session running · %d item%s"):format(#s.items, #s.items == 1 and "" or "s"), 0.37, 0.83, 0.76) end
        local l = CC.Version.Latest()
        if l then GameTooltip:AddLine(("Update available: %s (you have %s)"):format(l.v, CC.VERSION), 0.96, 0.64, 0.35) end
        GameTooltip:AddLine("Left-click: open   Right-click: loot popup", 0.7, 0.64, 0.54)
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

function CC.UpdateMinimap()
    if not btn then create() end
    btn:SetShown(not CC.DB().minimap.hide)
    place()
end

CC:On("LOGIN", function() CC.UpdateMinimap() end)
