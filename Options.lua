--[[ Jdru Postmortem: Options.lua

The page under Options > AddOns > Jdru Postmortem: what the addon does, its
settings and every slash command. Shared.lua adds it to the game and opens it.
]]

local _, ns = ...

local function Build()
    local f = CreateFrame("Frame")

    local desc = ns.OptionsHeader(f, ns.DESCRIPTION)
    local meter = ns.OptionsText(f, "GameFontHighlight", desc, -10, "")
    local plates = ns.OptionsText(f, "GameFontHighlight", meter, -6, "")
    local platesOn = ns.CreateButton(f, "Turn on", 70, function() ns.NameplatesButton() end)
    platesOn:SetPoint("LEFT", plates, "LEFT", 370, 0) -- after the line's text

    local checks = {}
    local function Check(key, text, onChange)
        local b = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
        local label = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        label:SetPoint("LEFT", b, "RIGHT", 6, 0)
        label:SetText(text)
        b:SetHitRectInsets(0, -label:GetStringWidth() - 6, 0, 0)
        b:SetScript("OnClick", function()
            ns.db[key] = b:GetChecked() and true or false
            if onChange then onChange() end
        end)
        checks[#checks + 1] = function() b:SetChecked(ns.db[key]) end
        return b
    end
    local function Below(b, anchor, y)
        b:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, y)
        return b
    end
    local toast = Below(Check("toast", "Show the popup after a fight with an enemy player"), plates, -10)
    local sound = Below(Check("sound", "Play a sound with it"), toast, 0)
    local cluck = Below(Check("cluck", "Cluck when you kill a player 10 or more levels below you"), sound, 0)
    local shareTitle = Below(Check("shareTitle", "Share your titles with friends who have Postmortem", ns.FriendsOptionsChanged), cluck, 0)
    local shareDeaths = Below(Check("shareDeaths", "Tell them when a player kills you: who, and where", ns.FriendsOptionsChanged), shareTitle, 0)
    local friendTitles = Below(Check("friendTitles", "Say in your chat when one of them earns a new title"), shareDeaths, 0)
    local minimap = Below(Check("minimap", "Show the minimap button", ns.UpdateMinimap), friendTitles, 0)
    local pin = Check("minimapPinned", "Pin it")
    pin:SetPoint("LEFT", minimap, "LEFT", 260, 0)

    local open = ns.CreateButton(f, "Your fights", 100, function() ns.Toggle() end)
    open:SetPoint("TOPLEFT", minimap, "BOTTOMLEFT", 0, -10)
    local test = ns.CreateButton(f, "Test", 70, function() ns.Test() end)
    test:SetPoint("LEFT", open, "RIGHT", 6, 0)
    local clear = ns.CreateButton(f, "Clear saved fights", 140, function() SlashCmdList.JDRUPOSTMORTEM("clear") end)
    clear:SetPoint("LEFT", test, "RIGHT", 6, 0)
    local reset = ns.CreateButton(f, "Reset popup position", 150, function() ns.ResetToast() end)
    reset:SetPoint("LEFT", clear, "RIGHT", 6, 0)

    local last = ns.OptionsText(f, "GameFontNormal", open, -18, "Commands")
    for i, c in ipairs(ns.COMMANDS) do
        last = ns.OptionsText(f, "GameFontHighlightSmall", last, i == 1 and -8 or -4, "|cffffd100" .. c[1] .. "|r  " .. c[2])
    end
    -- the last line: the page scrolls, with "Report all errors" under it (Shared.lua)
    f.last = ns.OptionsText(f, "GameFontDisableSmall", last, -14, "Move the popup in Edit Mode. You can set a key in Options > Keybindings > AddOns. The game hides most enemy spells, so after a /reload those casts only show as hidden.")

    local function Update()
        for _, u in ipairs(checks) do u() end
        local state = ns.MeterState()
        meter:SetText(state == "on" and "Damage meter: |cff50ff50on|r"
            or state == "off" and "Damage meter: |cffff5050off|r. Postmortem needs it: type /pm meter to turn it on."
            or "Damage meter: |cffff5050this game has none|r, so fights can't be recorded.")
        local off = ns.NameplatesOff()
        plates:SetText(off and "Enemy nameplates: |cffff9900off|r, so most enemy casts are missed."
            or "Enemy nameplates: |cff50ff50on|r")
        platesOn:SetShown(off)
    end
    ns.RefreshOptions = Update
    f:SetScript("OnShow", Update)
    Update()
    return f
end

ns.RegisterOptions(Build)
