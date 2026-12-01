--[[ Jdru Postmortem: Toast.lua

The popup after a fight. Left-click opens the breakdown, right-click dismisses.
]]

local _, ns = ...

local SECONDS = 15
local toast

-- The enemy the fight is about: your killer, else who you killed, else the biggest hitter
function ns.MainEnemy(recap)
    local want = recap.outcome == "died" and recap.killer or recap.outcome == "killed" and recap.victim
    for _, e in ipairs(recap.enemies) do
        if want and e.name == want then return e end
    end
    return recap.enemies[1]
end

-- "You died to Bob", with the others counted
function ns.Headline(recap)
    local e = ns.MainEnemy(recap)
    local verb
    if recap.outcome == "died" then
        verb = recap.killer == e.name and "|cffff5050You died to|r " or "|cffff5050You died|r fighting "
    elseif recap.outcome == "killed" then
        verb = e.killedByYou and "|cff50ff50You killed|r " or "|cff50ff50Enemy died:|r "
    else
        verb = "Fought "
    end
    local more = #recap.enemies - 1
    return verb .. ns.EnemyName(e) .. (more > 0 and (" and " .. more .. " more") or "")
end

local function Build()
    local f = CreateFrame("Button", "JdruPostmortemToast", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetSize(300, 54)
    f:SetPoint("TOP", 0, -170)
    f:SetFrameStrata("DIALOG")
    f:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    ns.SetPanelBackdrop(f, 16, 4)
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(32, 32)
    f.icon:SetPoint("LEFT", 12, 0)
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.title:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 10, -1)
    f.title:SetWidth(234)
    f.title:SetJustifyH("LEFT")
    f.title:SetWordWrap(false)
    f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.text:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -4)
    f.text:SetWidth(234)
    f.text:SetJustifyH("LEFT")
    f.text:SetWordWrap(false)
    f:SetScript("OnClick", function(self, button)
        self:Hide()
        if button == "LeftButton" then ns.ShowWindow(self.recap) end
    end)
    f:SetScript("OnEnter", function(self)
        self.hovered = true
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(ns.TITLE)
        GameTooltip:AddLine("Click for the breakdown. Right-click to dismiss.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    f:SetScript("OnLeave", function(self)
        self.hovered = nil
        GameTooltip:Hide()
    end)
    f:Hide()
    return f
end

local function Fill(recap)
    local e = ns.MainEnemy(recap)
    ns.SetClassIcon(toast.icon, e.class)
    toast.title:SetText(ns.Headline(recap))
    local bits = { ns.EnemyKind(e), (recap.duration or 0) .. "s" }
    if (recap.ccSeconds or 0) > 0 then bits[#bits + 1] = recap.ccSeconds .. "s controlled" end
    toast.text:SetText(table.concat(bits, "  |  "))
end

function ns.ShowToast(recap)
    toast = toast or Build()
    toast.recap = recap
    Fill(recap)
    toast:Show()
    if ns.db.sound and SOUNDKIT and SOUNDKIT.UI_TOAST_GENERIC then pcall(PlaySound, SOUNDKIT.UI_TOAST_GENERIC) end
    local shownAt = GetTime()
    toast.shownAt = shownAt
    local function fade()
        if not toast:IsShown() or toast.shownAt ~= shownAt then return end
        if toast.hovered then return C_Timer.After(1, fade) end
        toast:Hide()
    end
    C_Timer.After(SECONDS, fade)
end

-- Late details (a death, the killing blow) can change the wording
function ns.RefreshToast(recap)
    if toast and toast:IsShown() and toast.recap == recap then Fill(recap) end
end

-- A made-up fight, to see how it looks. Never saved.
function ns.Test()
    local recap = {
        when = time(), zone = "Test", duration = 24, outcome = "died", killer = "Testrogue", sample = true,
        enemies = {
            { name = "Testrogue", class = "ROGUE", level = 60, race = "Undead", total = 2950, dealt = 1800, spells = {
                { id = 1752, amount = 1250 }, { id = 8676, amount = 900 }, { id = 6603, amount = 800 } } },
            { name = "Testpriest", class = "PRIEST", level = 58, race = "Troll", total = 640, dealt = 0, spells = {
                { id = 585, amount = 640 } } },
        },
        mySpells = { { id = 6603, amount = 1800, target = "Testrogue" } },
        interrupts = 1, ccCount = 2, ccSeconds = 6.5,
        interrupted = { { t = 8, enemy = 1 } },
        deathHits = { { id = 1752, source = "Testrogue", amount = 410, before = 1.8, hp = 520 }, { id = 6603, source = "Testrogue", amount = 160, before = 0, hp = 110 } },
        maxHealth = 3600,
    }
    ns.live[recap] = {
        casts = {
            { t = -1, guid = "a", name = "Testrogue", class = "ROGUE", spell = 1784, kind = "cast" },
            { t = 0.5, guid = "a", name = "Testrogue", class = "ROGUE", spell = 8676, kind = "cast" },
            { t = 9, guid = "b", name = "Testpriest", class = "PRIEST", spell = 139, kind = "cast" },
        },
        cc = { { t = 1.2, icon = "Interface\\Icons\\Ability_CheapShot", text = "Stunned" } },
        log = {},
    }
    ns.ShowToast(recap)
end
