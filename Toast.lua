--[[ Jdru Postmortem: Toast.lua

The popup after a fight. Left-click opens the fight, right-click dismisses, drag
moves it unless it's pinned.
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
    for _, e in ipairs(recap.enemies) do
        if not e.pet then return e end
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
    return verb .. ns.EnemyName(e) .. ns.RivalIconText(e) .. (more > 0 and (" and " .. more .. " more") or "")
end

local function Place()
    local pos = ns.db.toastPos -- its centre, from the screen's bottom left
    toast:ClearAllPoints()
    if pos then
        toast:SetPoint("CENTER", UIParent, "BOTTOMLEFT", pos.x, pos.y)
    else
        toast:SetPoint("TOP", UIParent, "TOP", 0, -170)
    end
end

local function StopDrag(self)
    if not self.dragging then return end
    self.dragging = nil
    self.droppedAt = GetTime()
    self:StopMovingOrSizing()
    local x, y = self:GetCenter()
    if x and y then ns.db.toastPos = { x = x, y = y } end
    Place()
end

local function Build()
    local f = CreateFrame("Button", "JdruPostmortemToast", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetSize(300, 54)
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:SetDontSavePosition(true) -- saved in JdruPostmortemDB instead
    f:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    f:RegisterForDrag("LeftButton")
    ns.SetPanelBackdrop(f)
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(32, 32)
    f.icon:SetPoint("LEFT", 12, 0)
    -- a chicken on the corner while you hold "Certified Chicken"
    f.chicken = f:CreateTexture(nil, "OVERLAY")
    f.chicken:SetSize(18, 18)
    f.chicken:SetPoint("BOTTOMRIGHT", f.icon, "BOTTOMRIGHT", 6, -6)
    f.chicken:SetTexture(ns.CHICKEN_ICON)
    f.chicken:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    f.chicken:Hide()
    f.title =f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.title:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 10, -1)
    f.title:SetWidth(234)
    f.title:SetJustifyH("LEFT")
    f.title:SetWordWrap(false)
    f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.text:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -4)
    f.text:SetWidth(234)
    f.text:SetJustifyH("LEFT")
    f.text:SetWordWrap(false)
    f:SetScript("OnDragStart", function(self)
        if ns.db.toastPinned and not self.placing then return end -- /pm move drags it even when pinned
        self.dragging = true
        GameTooltip:Hide()
        self:StartMoving()
    end)
    f:SetScript("OnDragStop", StopDrag)
    f:SetScript("OnHide", function(self)
        self.placing = nil
        StopDrag(self)
    end)
    f:SetScript("OnClick", function(self, button)
        -- letting go after a drag isn't a click
        if self.dragging or (self.droppedAt and GetTime() - self.droppedAt < 0.2) then return end
        if button == "LeftButton" and self.action then
            self:Hide()
            return self.action()
        end
        if button == "LeftButton" and not self.recap then return end
        self:Hide()
        if button == "LeftButton" then ns.ShowWindow(self.recap) end
    end)
    f:SetScript("OnEnter", function(self)
        self.hovered = true
        if not self.recap then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(ns.TITLE)
        local title, _, record = ns.Rival(ns.MainEnemy(self.recap))
        if title then ns.AddRivalLines(title, record) end
        GameTooltip:AddLine("Click for the fight. Right-click to dismiss.", 1, 1, 1, true)
        if not ns.db.toastPinned then GameTooltip:AddLine("Drag to move.", 1, 1, 1) end
        GameTooltip:Show()
    end)
    f:SetScript("OnLeave", function(self)
        self.hovered = nil
        GameTooltip:Hide()
    end)
    f:Hide()
    return f
end

local function Get()
    toast = toast or Build()
    return toast
end

local function Fill(recap)
    local e = ns.MainEnemy(recap)
    ns.SetClassIcon(toast.icon, e.class)
    toast.chicken:SetShown(ns.IsChicken())
    toast.title:SetText(ns.Headline(recap))
    local bits = { ns.EnemyKind(e), (recap.duration or 0) .. "s" }
    if (recap.ccSeconds or 0) > 0 then bits[#bits + 1] = recap.ccSeconds .. "s CC'd" end
    toast.text:SetText(table.concat(bits, "  |  "))
end

function ns.ShowToast(recap, quiet)
    Get()
    toast.recap, toast.action, toast.meterState = recap, nil, nil
    Fill(recap)
    if not toast.dragging then Place() end
    toast:Show()
    if not quiet and ns.db.sound and SOUNDKIT and SOUNDKIT.UI_TOAST_GENERIC then ns.Try(PlaySound, SOUNDKIT.UI_TOAST_GENERIC) end
    local shownAt = GetTime()
    toast.shownAt = shownAt
    local function fade()
        if not toast:IsShown() or toast.shownAt ~= shownAt then return end
        if toast.hovered or toast.dragging then return C_Timer.After(1, fade) end
        toast:Hide()
    end
    C_Timer.After(SECONDS, fade)
end

-- After a fight with an enemy player that couldn't be recorded. It stays until dealt with.
function ns.ShowMeterToast(state)
    Get()
    toast.recap, toast.shownAt, toast.meterState = nil, nil, state
    toast.icon:SetTexCoord(0, 1, 0, 1)
    toast.icon:SetTexture("Interface\\Icons\\INV_Misc_PocketWatch_01")
    toast.chicken:Hide()
    if state == "off" then
        toast.title:SetText("|cffff5050Fight not recorded|r")
        toast.text:SetText("The damage meter is off. Click to turn it on.")
        toast.action = ns.MeterButton
    else
        toast.title:SetText("|cffff5050Fight not recorded|r")
        toast.text:SetText("This game has no damage meter.")
        toast.action = nil
    end
    if not toast.dragging then Place() end
    toast:Show()
end

-- Out of the way in combat, and back afterwards if it wasn't dealt with
local held

function ns.HoldToast()
    if not (toast and toast:IsShown()) then return end
    if toast.recap then
        held = { recap = toast.recap }
    elseif toast.meterState then -- "Fight not recorded": it stays until dealt with
        held = { meter = toast.meterState }
    elseif toast.placing then -- /pm move: "Drag me"
        held = { place = true }
    else
        return
    end
    toast:Hide()
end

function ns.ReturnToast()
    local h = held
    held = nil
    if not h or toast:IsShown() then return end
    if h.recap then
        ns.ShowToast(h.recap, true)
    elseif h.meter then
        ns.ShowMeterToast(h.meter)
    else
        ns.PlaceToast()
    end
end

-- Late details (a death, the killing blow) can change the wording
function ns.RefreshToast(recap)
    if toast and toast:IsShown() and toast.recap == recap then Fill(recap) end
end

---------------------------------------------------------------------------
-- Moving it
---------------------------------------------------------------------------
-- Shows an empty popup to drag about. It stays until it's right-clicked. A pinned
-- popup can be dragged while it's shown like this, and stays pinned afterwards.
function ns.PlaceToast()
    Get()
    toast.placing = true
    toast.recap, toast.action, toast.shownAt, toast.meterState = nil, nil, nil, nil
    ns.SetClassIcon(toast.icon, nil)
    toast.chicken:Hide()
    toast.title:SetText("Drag me")
    toast.text:SetText("Right-click when you're done.")
    if not toast.dragging then Place() end
    toast:Show()
end

function ns.ResetToast()
    ns.db.toastPos = nil
    if toast then Place() end
end

-- A made-up fight, to see how it looks. Never saved. record: see ns.Rival.
-- It has five enemies, with a rival of each kind, and no CC. Bubblebottom has the longest
-- name a player can have, to check the log's rows still fit.
local function Sample()
    local recap = {
        when = time(), zone = "Test", duration = 24, outcome = "died", killer = "Stabitha Postmort", sample = true, myLevel = 60,
        diedAt = 24,
        enemies = {
            { name = "Stabitha Postmort", guid = "a", record = { fights = 10, won = 3, lost = 6 }, class = "ROGUE", level = 60, race = "Undead",
                total = 2950, dealt = 1800, mine = 1800, spells = {
                { id = 1752, amount = 1250 }, { id = 8676, amount = 900 }, { id = 6603, amount = 800 } } },
            { name = "Smitey Postmort", guid = "b", record = { fights = 5, won = 1, lost = 2 }, class = "PRIEST", level = 45, race = "Troll",
                dead = true, killedByYou = true, diedAt = 18, -- a lowbie kill, for the stats
                total = 640, dealt = 700, mine = 700, spells = { { id = 585, amount = 640 } } },
            { name = "Brrtram Postmort", guid = "c", record = { fights = 3, won = 2, lost = 1 }, class = "MAGE", level = 59, race = "Undead",
                total = 400, dealt = 0, mine = 0, spells = { { id = 116, amount = 400 } }, buffsHidden = true },
            { name = "Bonkers Postmort", guid = "d", record = { fights = 2, won = 0, lost = 1 }, class = "WARRIOR", level = 60, race = "Tauren",
                total = 300, dealt = 0, mine = 0, spells = { { id = 6603, amount = 300 } } },
            { name = "Bubblebottom Postmort", guid = "e", class = "PALADIN", level = 60, race = "Human",
                total = 120, dealt = 600, mine = 600, spells = { { id = 20271, amount = 120 } } },
        },
        mySpells = { { id = 6603, amount = 1400 }, { id = 772, amount = 400 } },
        interrupts = 1, ccCount = 0, ccSeconds = 0,
        deathHits = { { id = 1752, source = "Stabitha Postmort", amount = 410, before = 1.8, hp = 520 }, { id = 6603, source = "Stabitha Postmort", amount = 160, before = 0, hp = 110, overkill = 50 } },
        maxHealth = 3600,
    }
    ns.live[recap] = {
        casts = {
            { t = -1, guid = "a", name = "Stabitha", spell = 1784, kind = "cast" },
            { t = 0.5, guid = "a", name = "Stabitha", spell = 8676, kind = "cast" },
            { t = 2.5, guid = "a", name = "Stabitha", spell = 1752, kind = "cast" },
            { t = 7, guid = "b", name = "Smitey", spell = 585, kind = "cast" },
            { t = 9, guid = "b", name = "Smitey", spell = 139, kind = "cast" },
            { t = 11, kind = "debuff", spell = 589 },
            { t = 14, guid = "a", name = "Stabitha", kind = "buff", spell = 5277 },
            { t = 12.5, kind = "avoid", action = "RESIST", you = true, bySpell = true },
            { t = 13.2, guid = "a", name = "Stabitha", kind = "hitThem", school = 1 },
            { t = 13.6, guid = "a", name = "Stabitha", kind = "hitThem", school = 8, crit = true },
            { t = 15.1, kind = "avoid", action = "PARRY", you = true },
            { t = 16.4, guid = "c", name = "Brrtram", kind = "avoid", action = "IMMUNE" },
            { t = 17.9, guid = "c", name = "Brrtram", kind = "avoid", action = "IMMUNE" },
            { t = 19.2, guid = "c", name = "Brrtram", kind = "avoid", action = "IMMUNE" },
            { t = 19.8, guid = "e", name = "Bubblebottom", kind = "hitThem", school = 1, crit = true },
            { t = 20.1, guid = "e", name = "Bubblebottom", kind = "avoid", action = "DODGE" },
            { t = 20.5, guid = "e", name = "Bubblebottom", kind = "avoid", action = "IMMUNE" },
            { t = 21.3, guid = "e", name = "Bubblebottom", kind = "avoid", action = "IMMUNE" },
            { t = 22.0, guid = "e", name = "Bubblebottom", kind = "avoid", action = "IMMUNE" },
            { t = 22.6, guid = "e", name = "Bubblebottom", kind = "avoid", action = "IMMUNE" },
        },
        myCasts = { { t = 1, spell = 100, guid = "a" }, { t = 4.2, spell = 772, guid = "a" } },
    }
    return recap
end

-- A short made-up fight: you, level 60, kill one enemy of a level
local function Kill(i, name, class, level)
    return {
        when = time() - i * 600, zone = "Test", duration = 12, outcome = "killed", victim = name .. " Postmort",
        sample = true, myLevel = 60, interrupts = 0, ccCount = 0, ccSeconds = 0,
        enemies = { { name = name .. " Postmort", guid = "kill" .. i, class = class, level = level, race = "Human",
            total = 80, dealt = 900, mine = 900, spells = { { id = 6603, amount = 80 } },
            dead = true, killedByYou = true, diedAt = 11 } },
        mySpells = { { id = 6603, amount = 900 } },
    }
end

-- chicken: add fights that earn "Certified Chicken" by its real rules: 4 of your 6
-- kills are 10+ levels below you. Nothing is saved or removed: they replace the saved
-- fights in the list until you reload or a real one is saved.
function ns.Test(chicken)
    ns.samples = { Sample() }
    if chicken then
        for i, k in ipairs({ { "Tiddles", "MAGE", 42 }, { "Wobbles", "PRIEST", 48 }, { "Smol", "WARLOCK", 40 },
            { "Fairfight", "WARRIOR", 60 }, { "Evenmatch", "HUNTER", 58 } }) do
            ns.samples[#ns.samples + 1] = Kill(i, k[1], k[2], k[3])
        end
        if ns.db.cluck then ns.Try(PlaySoundFile, ns.CLUCK_SOUND, "Master") end
    end
    ns.ShowToast(ns.samples[1])
    ns.RefreshWindow()
end
