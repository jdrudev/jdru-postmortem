--[[ Minimap.lua: the same file in every Jdru addon that has a minimap button. Don't
edit it in an addon: change jdru-template/patterns/Minimap.lua, then run sync.ps1.

The minimap button: click to open (ns.Toggle), right-click for a small menu, drag
to move it around the edge. Every Jdru addon's button looks and behaves the same,
and Jdru Addon Menu collects them all.

To use it: copy this file unchanged, add it to the .toc after Options.lua, and add
to DEFAULTS in Core.lua:  minimap = true, minimapPinned = false  (minimapAngle
is saved only once the player drags the button). Add a "Show the minimap
button" checkbox to Options.lua that sets ns.db.minimap and calls ns.UpdateMinimap().

Optional, for an addon whose button changes: ns.AddonIcon() returns the icon to
show instead of ns.ADDON_ICON, and ns.SetMinimapIcon(icon) changes it later.
ns.MinimapTooltip(tooltip) adds lines under the title.
]]

local addonName, ns = ...

-- The frame's name starts with the addon's folder name; the -dev copy shares it
local FRAME_NAME = addonName:gsub("%-dev$", "") .. "MinimapButton"

local DEFAULT_ANGLE = 225 -- degrees around the minimap: bottom-left, the usual spot for addon buttons

local button

-- The addon's own icon, or the one ns.AddonIcon picks
local function Icon()
    if ns.AddonIcon then
        local ok, icon = ns.Try(ns.AddonIcon)
        if ok and icon then return icon end
    end
    return ns.ADDON_ICON
end

local function Place()
    local angle = math.rad(ns.db.minimapAngle or DEFAULT_ANGLE)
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
    -- not owned by the button: addons that collect minimap buttons keep it hidden
    local menu = ns.ContextMenu(function(_, root)
        root:CreateTitle(ns.TITLE)
        root:CreateButton("Options", function() ns.OpenOptions() end)
        root:CreateCheckbox("Pin this button",
            function() return ns.db.minimapPinned end,
            function() ns.db.minimapPinned = not ns.db.minimapPinned end)
    end)
    if not menu then ns.OpenOptions() end -- no menus in this game
end

local function Build()
    button = CreateFrame("Button", FRAME_NAME, Minimap)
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
    icon:SetTexture(Icon())
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    button.icon = icon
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
        if ns.MinimapTooltip then ns.SafeCall(ns.MinimapTooltip, GameTooltip) end
        GameTooltip:AddLine("Click to open. Right-click for the menu.", 1, 1, 1)
        if not ns.db.minimapPinned then GameTooltip:AddLine("Drag to move.", 1, 1, 1) end
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

function ns.UpdateMinimap()
    if not Minimap or not ns.db then return end
    local show = ns.db.minimap
    if not button then
        if not show then return end
        Build()
    end
    Place()
    button:SetShown(show)
end

local ev = CreateFrame("Frame")
ns.RegisterEvents(ev, "PLAYER_LOGIN")
ev:SetScript("OnEvent", function(self)
    self:UnregisterAllEvents()
    if not ns.SafeCall(ns.UpdateMinimap) then ns.Print("couldn't add the minimap button.") end
end)

-- Changes the button's icon, for an addon whose icon changes
function ns.SetMinimapIcon(icon)
    if button then button.icon:SetTexture(icon or ns.ADDON_ICON) end
end
