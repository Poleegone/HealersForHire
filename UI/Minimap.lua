-- Healers for Hire: the minimap button (drag around the rim; left-click opens the
-- window, right-click opens Settings) with a badge for unread booking requests.
local _, H = ...

local Minimap_ = {}
H.Minimap = Minimap_

local button
local RADIUS = 80

local function Place()
    local angle = math.rad(H.db.settings.minimapAngle or 215)
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * RADIUS, math.sin(angle) * RADIUS)
end

local function Build()
    local T = H.Theme
    button = CreateFrame("Button", "HealersForHireMinimapButton", Minimap)
    button:SetSize(31, 31)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local icon = button:CreateTexture(nil, "BACKGROUND")
    icon:SetSize(20, 20)
    icon:SetPoint("CENTER", 0, 1)
    icon:SetTexture(T.ICON)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

    button.badge = CreateFrame("Frame", nil, button)
    button.badge:SetSize(16, 16)
    button.badge:SetPoint("TOPRIGHT", 2, 2)
    local dot = H.Widgets.Dot(button.badge, 16)
    dot:SetAllPoints()
    dot:SetVertexColor(T.Color("danger"))
    button.badge.text = T.Text(button.badge, 10, "text")
    button.badge.text:SetPoint("CENTER")
    button.badge.text:SetJustifyH("CENTER")

    button:SetScript("OnClick", function(_, which)
        if which == "RightButton" then H.UI:Open("settings") else H.UI:Toggle() end
    end)
    button:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local cx, cy = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale()
            H.db.settings.minimapAngle = math.deg(math.atan2(cy / scale - my, cx / scale - mx))
            Place()
        end)
    end)
    button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(H.TITLE, 1, 1, 1)
        GameTooltip:AddLine("Left-click: open or close", 0.8, 0.8, 0.8)
        GameTooltip:AddLine("Right-click: settings", 0.8, 0.8, 0.8)
        if (H.unread or 0) > 0 then
            GameTooltip:AddLine(("%d booking request%s waiting"):format(H.unread, H.unread == 1 and "" or "s"), 1, 0.8, 0.3)
        end
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", GameTooltip_Hide)
end

function Minimap_:Update()
    if not H.db or not Minimap then return end
    if not button then Build() end
    button:SetShown(not H.db.settings.minimapHide)
    Place()
    local count = H.unread or 0
    button.badge:SetShown(H.db.settings.notifyBadge and count > 0)
    button.badge.text:SetText(count > 9 and "9+" or tostring(count))
end

H:Listen("LOGIN", function() Minimap_:Update() end)
H:Listen("BADGE_CHANGED", function() Minimap_:Update() end)
H:Listen("CONTRACTS_CHANGED", function() Minimap_:Update() end)
