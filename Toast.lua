--[[ Jdru Postmortem: Toast.lua

The popup after a fight. Left-click opens the fight, right-click dismisses it.
It looks like the game's tooltips, with the enemy's class colour on its edge,
and it's moved in Edit Mode, like the game's own frames.

It also says when a friend died to a player (Friends.lua). Those wait their turn:
your own popups come first, and none shows in combat.
]]

local _, ns = ...

local SECONDS = 15
local toast
local editing -- Edit Mode is open: the popup shows as a placeholder to drag
local NextFriend -- shows the next friend's death if the popup is free (below)

-- The enemy the fight is about: your killer, else who you killed, else the biggest hitter
function ns.MainEnemy(recap)
    if recap.outcome == "died" then
        for _, e in ipairs(recap.enemies) do
            if ns.IsKiller(recap, e) then return e end
        end
    end
    local want = recap.duel and recap.duelWith or recap.outcome == "killed" and recap.victim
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
    if recap.duel == "won" and recap.outcome ~= "died" then
        verb = "|cff50ff50You won a duel against|r "
    elseif recap.duel == "lost" and recap.outcome ~= "died" then
        verb = "|cffff5050You lost a duel to|r "
    elseif recap.outcome == "died" then
        verb = ns.IsKiller(recap, e) and "|cffff5050You died to|r " or "|cffff5050You died|r fighting "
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

-- After a drag in Edit Mode (ns.EditModeMover in Shared.lua)
local function SavePos(self)
    local x, y = self:GetCenter()
    if x and y then ns.db.toastPos = { x = x, y = y } end
    Place()
end

-- The edge and the glow behind the icon in one colour: the enemy's class, or red
local function Tint(r, g, b)
    local f = toast
    if not (f.NineSlice and f.NineSlice.SetBorderColor and ns.Try(f.NineSlice.SetBorderColor, f.NineSlice, r, g, b)) then
        if f.SetBackdropBorderColor then ns.Try(f.SetBackdropBorderColor, f, r, g, b) end
    end
    f.glow:SetColorTexture(1, 1, 1, 1)
    if not ns.Try(f.glow.SetGradient, f.glow, "HORIZONTAL", CreateColor(r, g, b, 0.3), CreateColor(r, g, b, 0)) then
        f.glow:SetColorTexture(r, g, b, 0.12)
    end
end

local function Build()
    -- the tooltip's own frame and background (FOREVER.md: tooltip-shaped frames look like the tooltip)
    local made, f = ns.Try(CreateFrame, "Button", "JdruPostmortemToast", UIParent, ns.THEME.popup)
    if not made then
        f = CreateFrame("Button", "JdruPostmortemToast", UIParent)
        local bg = f:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0, 0, 0, 0.85)
    end
    f:SetSize(300, 54)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:SetDontSavePosition(true) -- saved in JdruPostmortemDB instead
    f:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    -- a glow from the left, behind the icon
    f.glow = f:CreateTexture(nil, "BORDER")
    f.glow:SetPoint("TOPLEFT", 4, -4)
    f.glow:SetPoint("BOTTOMLEFT", 4, 4)
    f.glow:SetWidth(170)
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
    f:SetScript("OnHide", function()
        C_Timer.After(0, NextFriend) -- the popup is free: a friend's death may be waiting
    end)
    f:SetScript("OnClick", function(self, button)
        if editing then return end
        if button == "LeftButton" and self.friend then
            local a = self.friend
            self:Hide()
            return ns.FriendOnMap(a)
        end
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
        if editing then
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:SetText(ns.TITLE)
            GameTooltip:AddLine("Drag to move the popup. The options page can put it back.", 1, 1, 1, true)
            return GameTooltip:Show()
        end
        if self.friend then return ns.FriendTooltip(self, self.friend) end
        if not self.recap then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(ns.TITLE)
        local title, _, record = ns.Rival(ns.MainEnemy(self.recap))
        if title then ns.AddRivalLines(title, record) end
        GameTooltip:AddLine("Click for the fight. Right-click to dismiss.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    f:SetScript("OnLeave", function(self)
        self.hovered = nil
        GameTooltip:Hide()
    end)
    f:Hide()
    return f
end

local SetEditing -- below

local function Get()
    if not toast then
        toast = Build()
        Place()
        -- it moves only while Edit Mode is open, in the Jdru pink box
        ns.EditModeMover(toast, { part = "Popup", onMoved = SavePos,
            onEnter = function() SetEditing(true) end, onExit = function() SetEditing(false) end })
    end
    return toast
end

local function Fill(recap)
    local e = ns.MainEnemy(recap)
    ns.SetClassIcon(toast.icon, e.class)
    Tint(ns.ClassColor(e.class))
    toast.chicken:SetShown(ns.IsChicken())
    toast.title:SetText(ns.Headline(recap))
    local bits = { ns.EnemyKind(e), (recap.duration or 0) .. "s" }
    if (recap.ccSeconds or 0) > 0 then bits[#bits + 1] = recap.ccSeconds .. "s CC'd" end
    toast.text:SetText(table.concat(bits, "  |  "))
end

-- Shows the popup with a sound, and hides it after a while unless the mouse is on it
local function ShowAndFade(quiet)
    toast:Show()
    if not quiet and ns.db.sound and SOUNDKIT and SOUNDKIT.UI_TOAST_GENERIC then ns.Try(PlaySound, SOUNDKIT.UI_TOAST_GENERIC) end
    local shownAt = GetTime()
    toast.shownAt = shownAt
    local function fade()
        if not toast:IsShown() or toast.shownAt ~= shownAt then return end
        if toast.hovered then return C_Timer.After(1, fade) end
        toast:Hide()
    end
    C_Timer.After(SECONDS, fade)
end

-- Your own popups replace a friend's death on show: it isn't put back
function ns.ShowToast(recap, quiet)
    if editing then return end -- the fight is in the list
    Get()
    toast.recap, toast.action, toast.meterState, toast.friend = recap, nil, nil, nil
    Fill(recap)
    ShowAndFade(quiet)
end

-- After a fight with an enemy player that couldn't be recorded. It stays until dealt with.
function ns.ShowMeterToast(state)
    if editing then return end
    Get()
    toast.recap, toast.shownAt, toast.meterState, toast.friend = nil, nil, state, nil
    toast.icon:SetTexCoord(0, 1, 0, 1)
    toast.icon:SetTexture("Interface\\Icons\\INV_Misc_PocketWatch_01")
    Tint(1, 0.31, 0.31)
    toast.chicken:Hide()
    toast.title:SetText("|cffff5050Fight not recorded|r")
    if state == "off" then
        toast.text:SetText("The damage meter is off. Click to turn it on.")
        toast.action = ns.MeterButton
    else
        toast.text:SetText("This game has no damage meter.")
        toast.action = nil
    end
    toast:Show()
end

-- Out of the way in combat, and back afterwards if it wasn't dealt with
local held

function ns.HoldToast()
    if editing or not (toast and toast:IsShown()) then return end
    if toast.recap then
        held = { recap = toast.recap }
    elseif toast.meterState then -- "Fight not recorded": it stays until dealt with
        held = { meter = toast.meterState }
    elseif toast.friend then -- a friend's death: back after combat if it's still fresh
        held = { friend = toast.friend }
    else
        return
    end
    toast:Hide()
end

-- A few seconds after combat (Fight.lua). Then any friend's death that waited.
function ns.ReturnToast()
    local h = held
    held = nil
    if h and not editing and not toast:IsShown() then
        if h.recap then
            ns.ShowToast(h.recap, true)
        elseif h.meter then
            ns.ShowMeterToast(h.meter)
        else
            table.insert(ns.friendQueue, 1, h.friend)
        end
    end
    NextFriend()
end

-- Late details (a death, the killing blow) can change the wording
function ns.RefreshToast(recap)
    if toast and toast:IsShown() and toast.recap == recap then Fill(recap) end
end

---------------------------------------------------------------------------
-- A friend died to a player. One at a time, oldest first, when the popup is free
-- and you're out of combat. A friend's newer death replaces their older one waiting.
---------------------------------------------------------------------------
local FRIEND_QUEUE = 3   -- waiting at most: a fourth pushes the oldest out
local FRIEND_STALE = 120 -- seconds: older than this when its turn comes, it's dropped
ns.friendQueue = {}

-- "Booty Bay, Stranglethorn Vale (27, 77)"
local function Where(a)
    local where = a.zone ~= "" and a.zone or "somewhere"
    if a.subzone ~= "" and a.subzone ~= a.zone then where = a.subzone .. ", " .. where end
    if a.x then where = where .. string.format(" (%d, %d)", math.floor(a.x * 100 + 0.5), math.floor(a.y * 100 + 0.5)) end
    return where
end

local function Level(a) return "Level " .. a.level .. " " .. ns.ClassName(a.class) end

local function ShowFriend(a)
    Get()
    toast.recap, toast.action, toast.meterState, toast.friend = nil, nil, nil, a
    ns.SetClassIcon(toast.icon, a.class)
    Tint(ns.ClassColor(a.class))
    toast.chicken:Hide()
    toast.title:SetText("|c" .. ns.ClassHex(a.friendClass) .. a.friend .. "|r |cffff5050was killed by|r |c" .. ns.ClassHex(a.class) .. a.killer .. "|r")
    toast.text:SetText(Level(a) .. "  |  " .. Where(a))
    ShowAndFade()
end

NextFriend = function()
    if editing or held or UnitAffectingCombat("player") or (toast and toast:IsShown()) then return end
    local q = ns.friendQueue
    while q[1] do
        local a = table.remove(q, 1)
        if GetTime() - a.at <= FRIEND_STALE then return ShowFriend(a) end
    end
end

-- From Friends.lua: a.friend died to a.killer (a.level, a.class) at a.zone, a.subzone,
-- and a.map, a.x, a.y if the game gave them
function ns.FriendDied(a)
    a.at = GetTime()
    if not ns.db.toast then -- popups are off: a line in chat instead
        return ns.Print(a.friend .. " was killed by " .. a.killer .. " (" .. Level(a) .. ") in " .. Where(a) .. ".")
    end
    local q = ns.friendQueue
    for i = #q, 1, -1 do
        if q[i].friend == a.friend then table.remove(q, i) end
    end
    q[#q + 1] = a
    while #q > FRIEND_QUEUE do table.remove(q, 1) end
    NextFriend()
end

-- Left-click: a pin on the map where they died, or the map of that zone
function ns.FriendOnMap(a)
    if not a.map or InCombatLockdown() then return end
    if a.x and C_Map and C_Map.CanSetUserWaypointOnMap and C_Map.SetUserWaypoint and UiMapPoint
        and ns.Call(C_Map.CanSetUserWaypointOnMap, a.map) then
        ns.Try(function()
            C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(a.map, a.x, a.y))
            if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then C_SuperTrack.SetSuperTrackedUserWaypoint(true) end
        end)
    end
    if OpenWorldMap then ns.Try(OpenWorldMap, a.map) end
end

-- The killer as an enemy from your own fights, or nil if you've never met
local function MetBefore(name)
    for _, recap in ipairs(ns.db.recaps) do
        for _, e in ipairs(recap.enemies) do
            if not e.pet and e.name == name and e.guid then return e end
        end
    end
    for guid, r in pairs(ns.db.rivals) do
        if r.name == name then return { guid = guid, name = r.name, class = r.class } end
    end
end

function ns.FriendTooltip(owner, a)
    GameTooltip:SetOwner(owner, "ANCHOR_BOTTOM")
    GameTooltip:SetText(ns.TITLE)
    local e = MetBefore(a.killer)
    local title, _, record = e and ns.Rival(e)
    if title then
        ns.AddRivalLines(title, record)
    elseif e then
        GameTooltip:AddLine("You've fought " .. a.killer .. " once.", 1, 1, 1, true)
    end
    GameTooltip:AddLine(a.map and "Click to see where on the map. Right-click to dismiss." or "Right-click to dismiss.", 1, 1, 1, true)
    GameTooltip:Show()
end

---------------------------------------------------------------------------
-- Moving it: in Edit Mode, like the game's own frames
---------------------------------------------------------------------------
-- The popup as a placeholder to drag: the pink box names it
SetEditing = function(on)
    editing = on
    if on then
        if toast.friend and toast:IsShown() then table.insert(ns.friendQueue, 1, toast.friend) end -- after Edit Mode
        toast.recap, toast.action, toast.shownAt, toast.meterState, toast.friend = nil, nil, nil, nil, nil
        toast.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        toast.icon:SetTexture(ns.ADDON_ICON)
        Tint(unpack(ns.THEME.copper))
        toast.chicken:Hide()
        toast.title:SetText("")
        toast.text:SetText("")
        toast:Show()
    else
        toast:Hide()
    end
end

-- Made at login, so it's there to place when Edit Mode opens
local loginEvents = CreateFrame("Frame")
ns.RegisterEvents(loginEvents, "PLAYER_LOGIN")
loginEvents:SetScript("OnEvent", function(self)
    self:UnregisterAllEvents()
    ns.SafeCall(Get)
end)

-- Back to where it starts, below the top of the screen
function ns.ResetToast()
    ns.db.toastPos = nil
    if toast then Place() end
    ns.Print("the popup is back at the top of the screen.")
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
        deathHits = { -- a crit, an absorbed hit and a mob's, for their notes
            { id = 8676, source = "Stabitha Postmort", guid = "a", by = "player", class = "ROGUE", amount = 620, before = 3.1, hp = 1210, crit = true },
            { id = 6603, source = "Mottled Boar", by = "mob", amount = 40, before = 2.4, hp = 590 },
            { id = 1752, source = "Stabitha Postmort", guid = "a", by = "player", class = "ROGUE", amount = 410, before = 1.8, hp = 520, absorbed = 120 },
            { id = 6603, source = "Stabitha Postmort", guid = "a", by = "player", class = "ROGUE", amount = 160, before = 0, hp = 110, overkill = 50 } },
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

-- A few more made-up fights for the list, minutes apart: two duels, a kill with a
-- healer who never hit you, and a fight nobody died in
local function Fights()
    local function enemy(guid, name, class, level, race, total, dealt, spells)
        return { name = name .. " Postmort", guid = guid, class = class, level = level, race = race,
            total = total, dealt = dealt, mine = dealt, spells = spells }
    end
    local function fight(mins, duration, outcome, enemies, mine)
        return { when = time() - mins * 60, zone = "Test", duration = duration, outcome = outcome, sample = true,
            myLevel = 60, interrupts = 0, ccCount = 0, ccSeconds = 0, enemies = enemies, mySpells = mine }
    end
    local out = {}
    local won = fight(10, 31, "fought", { enemy("dw", "Choppa", "WARRIOR", 60, "Orc", 1900, 2400,
        { { id = 12294, amount = 1100 }, { id = 6603, amount = 800 } }) }, { { id = 6603, amount = 2400 } })
    won.duel, won.duelWith = "won", "Choppa Postmort"
    out[#out + 1] = won
    local lost = fight(20, 18, "fought", { enemy("dl", "Frostina", "MAGE", 60, "Undead", 2700, 900,
        { { id = 116, amount = 1800 }, { id = 133, amount = 900 } }) }, { { id = 6603, amount = 900 } })
    lost.duel, lost.duelWith = "lost", "Frostina Postmort"
    out[#out + 1] = lost
    local rogue = enemy("kr", "Shivvy", "ROGUE", 59, "Undead", 1300, 2600, { { id = 1752, amount = 1300 } })
    rogue.dead, rogue.killedByYou, rogue.diedAt = true, true, 21
    local priest = { name = "Mendy Postmort", guid = "kp", class = "PRIEST", level = 60, race = "Troll", seen = true, spells = {}, total = 0 }
    local kill = fight(35, 22, "killed", { rogue, priest }, { { id = 6603, amount = 2600 } })
    kill.victim = rogue.name
    ns.live[kill] = { casts = {
        { t = 1, guid = "kr", name = "Shivvy", spell = 1752, kind = "cast" },
        { t = 8, guid = "kp", name = "Mendy", spell = 2061, kind = "heal" },
        { t = 14, guid = "kp", name = "Mendy", spell = 2061, kind = "heal" },
    } }
    out[#out + 1] = kill
    out[#out + 1] = fight(60, 14, "fought", { enemy("fh", "Pewpew", "HUNTER", 58, "Tauren", 700, 500,
        { { id = 3044, amount = 450 }, { id = 75, amount = 250 } }) }, { { id = 6603, amount = 500 } })
    return out
end

-- chicken: add fights that earn "Certified Chicken" by its real rules: 4 of your 7
-- kills are 10+ levels below you. Nothing is saved or removed: they replace the saved
-- fights in the list until you reload or a real one is saved.
function ns.Test(chicken)
    ns.samples = { Sample() }
    for _, recap in ipairs(Fights()) do ns.samples[#ns.samples + 1] = recap end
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

-- A made-up friend dying where you stand. It waits its turn like a real one.
function ns.TestFriend()
    local a = ns.WhereAmI()
    a.friend, a.friendClass, a.killer, a.level, a.class = "Bobsled", "PALADIN", "Stabitha Postmort", 60, "ROGUE"
    ns.FriendDied(a)
end
