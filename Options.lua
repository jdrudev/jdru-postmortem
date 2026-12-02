--[[ Jdru Postmortem: Options.lua

The page under Options > AddOns > Jdru Postmortem: what the addon does, its
settings and every slash command.
]]

local addonName, ns = ...

local category -- Settings category, for ns.OpenOptions

local function Build()
    local f = CreateFrame("Frame")
    f.name = ns.TITLE

    local icon = f:CreateTexture(nil, "ARTWORK")
    icon:SetSize(40, 40)
    icon:SetPoint("TOPLEFT", 16, -16)
    icon:SetTexture(ns.ADDON_ICON)
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", icon, "TOPRIGHT", 10, -2)
    local get = C_AddOns and C_AddOns.GetAddOnMetadata
    local version = get and get(addonName, "Version")
    -- the release tag, e.g. "v0.1.0"; a local copy still has the packager's placeholder
    version = version and (version:find("@") and "dev" or "v" .. version:gsub("^v", ""))
    title:SetText(ns.TITLE .. (version and ("  |cff999999" .. version .. "|r") or ""))

    local function Text(font, anchor, y, text)
        local fs = f:CreateFontString(nil, "OVERLAY", font)
        fs:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, y)
        fs:SetPoint("RIGHT", f, "RIGHT", -24, 0)
        fs:SetJustifyH("LEFT")
        fs:SetText(text)
        return fs
    end
    Text("GameFontDisableSmall", title, -4, ns.TAGLINE)
    local desc = Text("GameFontHighlight", icon, -14, ns.DESCRIPTION)
    local meter = Text("GameFontHighlight", desc, -10, "")

    local checks = {}
    local function Check(anchor, y, key, text, onChange)
        local b = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
        b:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, y)
        local label = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        label:SetPoint("LEFT", b, "RIGHT", 6, 0)
        label:SetText(text)
        b:SetScript("OnClick", function()
            ns.db[key] = b:GetChecked() and true or false
            if onChange then onChange() end
        end)
        checks[#checks + 1] = function() b:SetChecked(ns.db[key]) end
        return b
    end
    local toast = Check(meter, -10, "toast", "Show the popup after a fight with an enemy player")
    local sound = Check(toast, 0, "sound", "Play a sound with it")

    local minimap = Check(sound, 0, "minimap", "Show the minimap button", ns.UpdateMinimap)

    local open = ns.CreateButton(f, "Your fights", 110, function() ns.Toggle() end)
    open:SetPoint("TOPLEFT", minimap, "BOTTOMLEFT", 0, -10)
    local test = ns.CreateButton(f, "Test", 110, function() ns.Test() end)
    test:SetPoint("LEFT", open, "RIGHT", 6, 0)
    local clear = ns.CreateButton(f, "Clear saved fights", 140, function() SlashCmdList.JDRUPOSTMORTEM("clear") end)
    clear:SetPoint("LEFT", test, "RIGHT", 6, 0)

    local last = Text("GameFontNormal", open, -18, "Commands")
    for i, c in ipairs(ns.COMMANDS) do
        last = Text("GameFontHighlightSmall", last, i == 1 and -8 or -4, "|cffffd100" .. c[1] .. "|r  " .. c[2])
    end
    Text("GameFontDisableSmall", last, -14, "You can set a key in Options > Keybindings > AddOns. Drag the popup to move it. The game hides most enemy spells, so after a /reload those casts only show as hidden.")

    local function Update()
        for _, u in ipairs(checks) do u() end
        local state = ns.MeterState()
        meter:SetText(state == "on" and "Damage meter: |cff50ff50on|r"
            or state == "off" and "Damage meter: |cffff5050off|r. Postmortem needs it: type /pm meter to turn it on."
            or "Damage meter: |cffff5050this game has none|r, so fights can't be recorded.")
    end
    f:SetScript("OnShow", Update)
    Update()
    return f
end

local function Register()
    if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory) then return end
    category = Settings.RegisterCanvasLayoutCategory(Build(), ns.TITLE)
    Settings.RegisterAddOnCategory(category)
end

function ns.OpenOptions()
    if not category or InCombatLockdown() then return end -- the panel is restricted in combat
    Settings.OpenToCategory(category:GetID())
end

local ev = CreateFrame("Frame")
ns.RegisterEvents(ev, "PLAYER_LOGIN")
ev:SetScript("OnEvent", function(self)
    self:UnregisterAllEvents()
    local ok, err = pcall(Register)
    if not ok then ns.Print("couldn't add the options page: " .. tostring(err)) end
end)
