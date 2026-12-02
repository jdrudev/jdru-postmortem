--[[ Jdru Postmortem: Minimap.lua

The minimap button: left-click for the fight list, right-click for a small
menu, drag to move it around the edge.
]]

local _, ns = ...

local button

local function Place()
    local angle = math.rad(ns.db.minimapAngle)
    local radius = Minimap:GetWidth() / 2 + 5
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

local function FollowCursor()
    local mx, my = Minimap:GetCenter()
    local scale = Minimap:GetEffectiveScale()
    local x, y = GetCursorPosition()
    if not mx then return end
    ns.db.minimapAngle = math.deg(math.atan2(y / scale - my, x / scale - mx)) % 360
    Place()
end

local function StopFollowing(self) self:SetScript("OnUpdate", nil) end

local function ShowMenu()
    if not (MenuUtil and MenuUtil.CreateContextMenu) then return ns.OpenOptions() end
    -- not on the button: addons that collect minimap buttons keep it hidden
    MenuUtil.CreateContextMenu(UIParent, function(_, root)
        root:CreateTitle(ns.TITLE)
        root:CreateButton("Options", function() ns.OpenOptions() end)
        root:CreateButton("Show popup to move it", function() ns.PlaceToast() end)
        root:CreateCheckbox("Pin popup",
            function() return ns.db.toastPinned end,
            function() ns.db.toastPinned = not ns.db.toastPinned end)
        root:CreateButton("Reset popup position", function() ns.ResetToast() end)
        root:CreateCheckbox("Pin this button",
            function() return ns.db.minimapPinned end,
            function() ns.db.minimapPinned = not ns.db.minimapPinned end)
    end)
end

local function Build()
    button = CreateFrame("Button", "JdruPostmortemMinimapButton", Minimap)
    button:SetSize(31, 31)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight", "ADD")

    local background = button:CreateTexture(nil, "BACKGROUND")
    background:SetSize(20, 20)
    background:SetPoint("TOPLEFT", 7, -5)
    background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetSize(17, 17)
    icon:SetPoint("TOPLEFT", 7, -6)
    icon:SetTexture(ns.AddonIcon()) -- a chicken while you hold "Certified Chicken"
    button.icon = icon
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetScript("OnClick", function(_, which)
        GameTooltip:Hide()
        if which == "RightButton" then ShowMenu() else ns.Toggle() end
    end)
    button:SetScript("OnDragStart", function(self)
        if ns.db.minimapPinned then return end
        GameTooltip:Hide()
        self:SetScript("OnUpdate", FollowCursor)
    end)
    button:SetScript("OnDragStop", StopFollowing)
    button:SetScript("OnHide", StopFollowing)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(ns.TITLE)
        if ns.IsChicken() then GameTooltip:AddLine("Certified Chicken: you keep killing players far below your level.", 1, 0.3, 0.3, true) end
        GameTooltip:AddLine("Click for your fights. Right-click for the menu.", 1, 1, 1)
        if not ns.db.minimapPinned then GameTooltip:AddLine("Drag to move.", 1, 1, 1) end
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

function ns.UpdateMinimap()
    if not Minimap then return end
    if not button then
        if not ns.db.minimap then return end
        Build()
    end
    Place()
    button:SetShown(ns.db.minimap)
end

local ev = CreateFrame("Frame")
ns.RegisterEvents(ev, "PLAYER_LOGIN")
ev:SetScript("OnEvent", function(self)
    self:UnregisterAllEvents()
    ns.UpdateMinimap()
end)

-- The button's icon, for the chicken
function ns.SetMinimapIcon(icon)
    if button then button.icon:SetTexture(icon) end
end
