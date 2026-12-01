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
    f:SetScript("OnDragStart", function(self)
        if ns.db.toastPinned then return end
        self.dragging = true
        GameTooltip:Hide()
        self:StartMoving()
    end)
    f:SetScript("OnDragStop", StopDrag)
    f:SetScript("OnHide", StopDrag)
    f:SetScript("OnClick", function(self, button)
        -- letting go after a drag isn't a click
        if self.dragging or (self.droppedAt and GetTime() - self.droppedAt < 0.2) then return end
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
    toast.title:SetText(ns.Headline(recap))
    local bits = { ns.EnemyKind(e), (recap.duration or 0) .. "s" }
    if (recap.ccSeconds or 0) > 0 then bits[#bits + 1] = recap.ccSeconds .. "s CC'd" end
    toast.text:SetText(table.concat(bits, "  |  "))
end

function ns.ShowToast(recap, quiet)
    Get()
    toast.recap = recap
    Fill(recap)
    if not toast.dragging then Place() end
    toast:Show()
    if not quiet and ns.db.sound and SOUNDKIT and SOUNDKIT.UI_TOAST_GENERIC then pcall(PlaySound, SOUNDKIT.UI_TOAST_GENERIC) end
    local shownAt = GetTime()
    toast.shownAt = shownAt
    local function fade()
        if not toast:IsShown() or toast.shownAt ~= shownAt then return end
        if toast.hovered or toast.dragging then return C_Timer.After(1, fade) end
        toast:Hide()
    end
    C_Timer.After(SECONDS, fade)
end

-- Out of the way in combat, and back afterwards if it wasn't dealt with
local held

function ns.HoldToast()
    if not (toast and toast:IsShown() and toast.recap) then return end
    held = toast.recap
    toast:Hide()
end

function ns.ReturnToast()
    local recap = held
    held = nil
    if recap and not toast:IsShown() then ns.ShowToast(recap, true) end
end

-- Late details (a death, the killing blow) can change the wording
function ns.RefreshToast(recap)
    if toast and toast:IsShown() and toast.recap == recap then Fill(recap) end
end

---------------------------------------------------------------------------
-- Moving it
---------------------------------------------------------------------------
-- Shows an empty popup to drag about. It stays until it's right-clicked.
function ns.PlaceToast()
    Get()
    ns.db.toastPinned = false
    toast.recap, toast.shownAt = nil, nil
    ns.SetClassIcon(toast.icon, nil)
    toast.title:SetText("Drag me")
    toast.text:SetText("Right-click when you're done.")
    if not toast.dragging then Place() end
    toast:Show()
end

function ns.ResetToast()
    ns.db.toastPos = nil
    if toast then Place() end
end

-- Made-up fights, to see how it looks. Never saved. record: see ns.Rival.
local function OneEnemy()
    local recap = {
        when = time(), zone = "Riverglades", duration = 9, outcome = "died", killer = "Brrtram Postmort", sample = true,
        diedAt = 9.5,
        enemies = {
            { name = "Brrtram Postmort", guid = "a", record = { fights = 2, won = 0, lost = 2 }, class = "MAGE", level = 41, race = "Undead",
                total = 2419, dealt = 263, mine = 263, auras = { [11426] = "start", [1326891] = "start" }, spells = {
                { id = 8408, amount = 953 }, { id = 8492, amount = 942, deadly = true }, { id = 1240044, amount = 289 },
                { id = 1260198, amount = 96 }, { id = 116, amount = 71 }, { id = 6131, amount = 68 } } },
        },
        mySpells = { { id = 10412, amount = 263 } },
        interrupts = 0, cc = { { t = 0.2, dur = 3.1 }, { t = 6.6, dur = 2.9, type = "ROOT" } },
        ccSpans = { { from = 0.2, to = 3.3, freed = true }, { from = 6.6, to = 9.5 } }, ccCount = 2, ccSeconds = 6,
        deathHits = {
            { id = 116, source = "Brrtram Postmort", amount = 71, before = 9.5, hp = 1932 },
            { id = 1240044, source = "Brrtram Postmort", amount = 289, before = 6.8, hp = 1861 },
            { id = 8408, source = "Brrtram Postmort", amount = 634, before = 6.4, hp = 1572 },
            { id = 8408, source = "Brrtram Postmort", amount = 319, before = 3.1, hp = 938 },
            { id = 6131, source = "Brrtram Postmort", amount = 68, before = 2.9, hp = 619 },
            { id = 1260198, source = "Brrtram Postmort", amount = 96, before = 2.9, hp = 551 },
            { id = 8492, source = "Brrtram Postmort", amount = 942, before = 0, hp = 455, overkill = 487 },
        },
        maxHealth = 1932,
    }
    ns.live[recap] = {
        casts = {
            { t = -1, guid = "a", name = "Brrtram", spell = 116, kind = "cast" },
            { t = 1.9, guid = "a", name = "Brrtram", spell = 8408, kind = "cast" },
            { t = 5.9, guid = "a", name = "Brrtram", spell = 8408, kind = "cast" },
        },
        myCasts = { { t = 1.4, spell = 20594, guid = "a" }, { t = 7.2, spell = 10412, guid = "a" } },
    }
    return recap
end

-- Hidden hits of one school at these times, as a saved fight has them
local function Hits(out, school, times, crits)
    for _, t in ipairs(times) do
        out[#out + 1] = { t = t, seq = #out + 1, hidden = true, school = school, kind = "struck", crit = crits and crits[t] or nil }
    end
end

local function Cast(out, t, guid, name) out[#out + 1] = { t = t, seq = #out + 1, hidden = true, guid = guid, name = name } end

-- Last hits before dying: { source, spell, amount, seconds before, health, overkill }
local function DeathHits(list)
    local out = {}
    for i, h in ipairs(list) do
        out[i] = { source = h[1] .. " Postmort", id = h[2], amount = h[3], before = h[4], hp = h[5], overkill = h[6] }
        if h[1] == "Nibbles" or h[1] == "Hawk" then out[i].source = h[1] end -- pets
    end
    return out
end

local function TwoEnemies()
    local casts = {}
    Cast(casts, 6, "e", "Fizzlebum")
    Hits(casts, 16, { 7.7 })
    Hits(casts, 1, { 13.3, 14, 14.3, 15.3, 16.3, 16.8, 17.4, 18, 18.8, 19.8, 20.1, 22.8, 25.7, 26, 26.7, 27.4, 27.6, 29 },
        { [14.3] = true, [16.8] = true, [25.7] = true })
    Hits(casts, 1, { 29.7, 31.8, 32.6, 33.2, 35.4, 35.7, 37.4, 38.2, 38.6, 39 }) -- these are in deathHits too
    local mine = {}
    for i, c in ipairs({ { -2, 8161 }, { -1, 8512 }, { 0, 8058 }, { 1.5, 17364, "e" }, { 4.1, 20594, "e" }, { 26.6, 10412, "e" },
        { 30.5, 17364, "d" }, { 32.9, 8190, "d" }, { 36.3, 8010, "d" } }) do
        mine[i] = { t = c[1], seq = 100 + i, spell = c[2], guid = c[3] or false }
    end
    return {
        when = time() - 360, zone = "Riverglades", duration = 39, diedAt = 39, outcome = "died", killer = "Furgus Postmort",
        victim = "Fizzlebum Postmort", sample = true,
        enemies = {
            { name = "Furgus Postmort", guid = "d", class = "DRUID", level = 42, race = "Windshaper Skyborne", total = 2013, dealt = 690, mine = 690,
                spells = { { id = 22827, amount = 679, deadly = true }, { id = 1823, amount = 568 }, { id = 6603, amount = 428 }, { id = 5201, amount = 338 } } },
            { name = "Fizzlebum Postmort", guid = "e", class = "MAGE", level = 41, race = "Undead", total = 320, dealt = 268, mine = 268,
                dead = true, killedByYou = true, diedAt = 26.6, spells = { { id = 8408, amount = 320 } } },
        },
        mySpells = { { id = 10412, amount = 268 }, { id = 6603, amount = 213 }, { id = 17364, amount = 210 }, { id = 439440, amount = 208 }, { id = 8187, amount = 59 } },
        interrupts = 0, cc = { { t = 7.7, dur = 5 }, { t = 20.1, dur = 3.9, type = "STUN" } },
        ccSpans = { { from = 7.7, to = 12.7, freed = true }, { from = 20.1, to = 24, freed = true } }, ccCount = 2, ccSeconds = 8.9, casts = casts, myCasts = mine, maxHealth = 1932,
        deathHits = DeathHits({
            { "Furgus", 1823, 145, 9.3, 640 }, { "Furgus", 5201, 170, 7.1, 503 }, { "Furgus", 1823, 66, 6.3, 341 }, { "Furgus", 6603, 104, 6.2, 275 },
            { "Furgus", 6603, 50, 4.1, 178 }, { "Furgus", 1823, 66, 3.2, 128 }, { "Furgus", 6603, 52, 1.8, 422 }, { "Furgus", 1823, 73, 1.5, 370 },
            { "Furgus", 6603, 50, 0.8, 297 }, { "Furgus", 22827, 280, 0, 247, 33 },
        }),
    }
end

local function ThreeEnemies()
    local casts = {}
    Hits(casts, 8, { 1.1, 1.1 })
    Cast(casts, 1.7, "a", "Brrtram")
    Hits(casts, 16, { 2.7 })
    Hits(casts, 1, { 4.2 })
    Cast(casts, 4.7, "a", "Brrtram")
    Hits(casts, 1, { 4.7, 4.8, 4.9, 5.1 })
    Hits(casts, 8, { 5.1 })
    Hits(casts, 16, { 5.6 })
    Hits(casts, 1, { 5.8 })
    Cast(casts, 6, "c", "Bonkers")
    Cast(casts, 8, "b", "Pewbert")
    Cast(casts, 8.6, "a", "Brrtram")
    Hits(casts, 1, { 6.5, 6.8, 6.9, 7.8, 8, 8.5, 8.5, 8.7, 9.3, 9.5 }) -- these are in deathHits too
    return {
        when = time() - 1260, zone = "Riverglades", duration = 9, diedAt = 9.5, outcome = "died", killer = "Brrtram Postmort", sample = true,
        enemies = {
            { name = "Pewbert Postmort", guid = "b", class = "HUNTER", level = 44, race = "Tauren", total = 1020, dealt = 0, mine = 0, spells = {
                { id = 6603, amount = 383 }, { id = 75, amount = 325 }, { id = 20901, amount = 214 }, { id = 1293525, amount = 68 }, { id = 17256, amount = 30 } } },
            { name = "Brrtram Postmort", guid = "a", record = { fights = 2, won = 0, lost = 2 }, class = "MAGE", level = 41, race = "Undead",
                total = 695, dealt = 0, mine = 0, auras = { [11426] = "start", [1326891] = "start" },
                spells = { { id = 8408, amount = 320 }, { id = 1240044, amount = 298, deadly = true }, { id = 116, amount = 77 } } },
            { name = "Bonkers Postmort", guid = "c", class = "WARRIOR", level = 44, race = "Tauren", total = 440, dealt = 813, mine = 813, spells = {
                { id = 7379, amount = 168 }, { id = 11565, amount = 151 }, { id = 6603, amount = 96 }, { id = 11572, amount = 21 }, { id = 1291698, amount = 4 } } },
        },
        mySpells = { { id = 6603, amount = 338 }, { id = 10412, amount = 279 }, { id = 26367, amount = 130 }, { id = 17364, amount = 129 } }, mySpellsAll = true,
        interrupts = 0, cc = { { t = 1.7, dur = 2.8, type = "ROOT" }, { t = 5.6, dur = 3.7, type = "STUN" } },
        ccSpans = { { from = 1.7, to = 4.5, freed = true }, { from = 5.6, to = 9.3, freed = true } }, ccCount = 2, ccSeconds = 6.5, casts = casts, maxHealth = 1932,
        myCasts = { { t = 1.1, seq = 1.5, spell = 17364, guid = "c" }, { t = 5.1, seq = 11.5, spell = 17364, guid = "c" }, { t = 6.9, seq = 100, spell = 10412, guid = "c" } },
        deathHits = DeathHits({
            { "Bonkers", 7379, 168, 2.9, 1038 }, { "Bonkers", 11572, 21, 2.6, 870 }, { "Nibbles", 6603, 73, 2.1, 849 }, { "Pewbert", 75, 221, 1.5, 776 },
            { "Bonkers", 11565, 151, 1, 555 }, { "Bonkers", 1291698, 1, 1, 404 }, { "Hawk", 6603, 39, 0.8, 403 }, { "Nibbles", 6603, 75, 0.8, 364 },
            { "Pewbert", 20901, 214, 0.8, 289 }, { "Brrtram", 1240044, 298, 0, 75, 223 },
        }),
    }
end

-- Four enemies, with a rival of each kind
local function Four()
    local recap = {
        when = time(), zone = "Test", duration = 24, outcome = "died", killer = "Stabitha Postmort", sample = true,
        diedAt = 24,
        enemies = {
            { name = "Stabitha Postmort", guid = "a", record = { fights = 10, won = 3, lost = 6 }, class = "ROGUE", level = 60, race = "Undead",
                total = 2950, dealt = 1800, mine = 1800, spells = {
                { id = 1752, amount = 1250 }, { id = 8676, amount = 900 }, { id = 6603, amount = 800 } } },
            { name = "Smitey Postmort", guid = "b", record = { fights = 5, won = 1, lost = 2 }, class = "PRIEST", level = 58, race = "Troll",
                total = 640, dealt = 0, mine = 0, spells = { { id = 585, amount = 640 } } },
            { name = "Brrtram Postmort", guid = "c", record = { fights = 3, won = 2, lost = 1 }, class = "MAGE", level = 59, race = "Undead",
                total = 400, dealt = 0, mine = 0, spells = { { id = 116, amount = 400 } } },
            { name = "Bonkers Postmort", guid = "d", record = { fights = 2, won = 0, lost = 1 }, class = "WARRIOR", level = 60, race = "Tauren",
                total = 300, dealt = 0, mine = 0, spells = { { id = 6603, amount = 300 } } },
        },
        mySpells = { { id = 6603, amount = 1400 }, { id = 772, amount = 400 } },
        interrupts = 1, ccCount = 2, ccSeconds = 6.5,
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
        },
        myCasts = { { t = 1, spell = 100, guid = "a" }, { t = 4.2, spell = 772, guid = "a" } },
    }
    return recap
end

function ns.Test(all)
    -- these replace the saved fights in the list until you reload or a real one is saved
    ns.samples = all and { Four() } or { OneEnemy(), TwoEnemies(), ThreeEnemies() }
    ns.ShowToast(ns.samples[1])
    ns.RefreshWindow()
end
