--[[ Jdru Postmortem: Titles.lua

Your titles, and the banner on top of the fight list that shows them.

The core title is your rank: how many players you kill for each time you die, over
every fight. Kills of players far below your level don't count. The special title is
secret: it's earned by how you've fought lately (the saved fights), and only the one
you hold is ever described. "Certified Chicken" replaces both. The numbers behind
the titles are never shown anywhere.

Titles go to friends as keys ("menace", "chew:ROGUE"), so a newer version's titles
still arrive: a key this version doesn't know shows as a newer title.
]]

local _, ns = ...

local ICONS = "Interface\\Icons\\"
local CHICKEN = "chicken"
local MIN_RESULTS = 5 -- kills and deaths before you get a rank
local QUICK_DEATH = 8 -- seconds: a death this soon into a fight is quick

-- The ladder, worst first. min: kills per death to reach it. kills: kills needed too.
local CORE = {
    { key = "passing", name = "Just Passing Through", icon = "INV_Misc_Map_01" },
    { key = "victim", name = "Professional Victim", icon = "Ability_Rogue_FeignDeath", min = 0 },
    { key = "sport", name = "Good Sport", icon = "INV_Shield_06", min = 0.33 },
    { key = "balanced", name = "Perfectly Balanced", icon = "Ability_Warrior_DefensiveStance", min = 0.8 },
    { key = "dangerous", name = "Slightly Dangerous", icon = "INV_Sword_04", min = 1.25 },
    { key = "menace", name = "Public Menace", icon = "Ability_Rogue_Eviscerate", min = 2 },
    { key = "legend", name = "Local Legend", icon = "INV_Misc_Bone_HumanSkull_01", min = 4, kills = 10 },
}

local CHICKEN_TITLE = { key = CHICKEN, name = "Certified Chicken", desc = "You keep killing players far below your level." }

-- Secret titles, the first that fits wins. r: what the saved fights add up to (Recent).
local SPECIALS = {
    { key = "avenger", name = "Avenger", desc = "You killed a player who had just killed one of your friends.",
        test = function(r) return r.avenged >= 1 end },
    { key = "underdog", name = "Underdog", desc = "Outnumbered, and winning anyway.",
        test = function(r) return r.underdog >= 2 end },
    { key = "wingman", name = "Wingman", desc = "You and a friend with Postmortem keep winning together.",
        test = function(r) return r.wingman >= 3 end },
    { key = "grudge", name = "Grudge Holder", desc = "You've beaten the same player again and again.",
        test = function(r) return r.grudge end },
    { key = "project", name = "Personal Project", desc = "The same player keeps killing you. You're their project now.",
        test = function(r) return r.project end },
    { key = "glass", name = "Glass Cannon", desc = "You hit hard, and fold just as fast.",
        test = function(r) return r.deaths >= 3 and r.dealt > r.taken and r.quick * 2 > r.deaths end },
    { key = "chew", test = function(r) return r.chew end }, -- "Rogue Chew Toy": its key carries the class
    { key = "cc", name = "Crowd Control Enthusiast", desc = "You spend a lot of every fight unable to act.",
        test = function(r) return r.seconds > 0 and r.cc / r.seconds > 1 / 3 end },
    { key = "magnet", name = "Magnet for Trouble", desc = "Most of your fights are against more than one player.",
        test = function(r) return r.fights >= 3 and r.outnumbered * 2 > r.fights end },
}

local byKey = { [CHICKEN] = CHICKEN_TITLE }
for _, t in ipairs(CORE) do byKey[t.key] = t end
for _, t in ipairs(SPECIALS) do
    if t.name then byKey[t.key] = t end -- not "chew": only "chew:CLASS" is a title
end

local function IsClass(class) return RAID_CLASS_COLORS and RAID_CLASS_COLORS[class] ~= nil end

-- A title's name, icon and description by its key, or nil if this version doesn't know it
local function Info(key)
    if type(key) ~= "string" then return nil end
    local class = key:match("^chew:(%u+)$")
    if class and IsClass(class) then
        local name = ns.ClassName(class)
        return { key = key, name = name .. " Chew Toy", desc = "Most of the players who kill you are " .. name .. "s." }
    end
    return byKey[key]
end

---------------------------------------------------------------------------
-- Working them out
---------------------------------------------------------------------------
local function CoreKey(s)
    local kills, deaths, low = s.kills or 0, s.deaths or 0, s.lowKills or 0
    if low >= 3 and low * 4 >= kills then return CHICKEN end
    local fair = kills - low
    if fair + deaths < MIN_RESULTS then return "passing" end
    local ratio = deaths > 0 and fair / deaths or fair
    for i = #CORE, 2, -1 do
        local t = CORE[i]
        if ratio >= t.min and fair >= (t.kills or 0) then return t.key end
    end
end

-- What a list of fights adds up to, for the secret titles
local function Recent(recaps)
    local r = { fights = 0, kills = 0, deaths = 0, dealt = 0, taken = 0, quick = 0, cc = 0, seconds = 0,
        outnumbered = 0, underdog = 0, avenged = 0, wingman = 0 }
    local killers = {}
    for _, recap in ipairs(recaps) do
        local players, kills = 0, 0
        for _, e in ipairs(recap.enemies) do
            if not e.pet then players = players + 1 end
            if e.killedByYou then kills = kills + 1 end
            r.taken = r.taken + (e.total or 0)
            r.dealt = r.dealt + ns.DamageTo(recap, e)
            local _, _, record = ns.Rival(e)
            if record and record.won >= 3 then r.grudge = true end
            if record and record.lost >= 3 then r.project = true end
        end
        local died = recap.outcome == "died"
        local seconds = died and recap.diedAt or recap.duration or 0
        r.fights, r.kills = r.fights + 1, r.kills + kills
        r.seconds, r.cc = r.seconds + seconds, r.cc + (recap.ccSeconds or 0)
        if players > 1 then
            r.outnumbered = r.outnumbered + 1
            r.underdog = r.underdog + kills
        end
        if recap.avenged then r.avenged = r.avenged + 1 end
        if recap.withFriend and kills > 0 then r.wingman = r.wingman + 1 end
        if died then
            r.deaths = r.deaths + 1
            if seconds <= QUICK_DEATH then r.quick = r.quick + 1 end
            for _, e in ipairs(recap.enemies) do
                if e.class and recap.killer and (recap.killer == e.name or ns.PetOwner(recap, recap.killer) == e) then
                    killers[e.class] = (killers[e.class] or 0) + 1
                    break
                end
            end
        end
    end
    if r.deaths >= 4 then
        for class, n in pairs(killers) do
            if n * 2 > r.deaths then r.chew = "chew:" .. class end
        end
    end
    return r
end

local function SpecialKey(recaps)
    local r = Recent(recaps)
    for _, t in ipairs(SPECIALS) do
        if t.test(r) then return t.key == "chew" and r.chew or t.key end
    end
end

-- Your core and special title keys. special is nil if you hold none; both are nil
-- before your first fight. shown: by the made-up fights while they're up, else by
-- your saved ones (what friends see, and what's announced).
function ns.MyTitles(shown)
    if not ns.db then return nil end
    local s = ns.Stats(not shown)
    if (s.fights or 0) == 0 then return nil end
    local core = CoreKey(s)
    if core == CHICKEN then return core end
    return core, SpecialKey(shown and ns.Fights() or ns.db.recaps)
end

-- A title's name. Keys this version doesn't know: "a newer title".
function ns.TitleText(key)
    local t = Info(key)
    return t and t.name or "|cff999999a newer title|r"
end

function ns.IsKnownTitle(key) return Info(key) ~= nil end

-- Could this be a title, maybe from a newer version? A friend's is taken only if so.
function ns.IsTitleKey(key)
    if type(key) ~= "string" or #key > 32 then return false end
    if key:match("^[a-z]+$") then return true end
    local class = key:match("^chew:(%u+)$")
    return class ~= nil and IsClass(class)
end

function ns.IsChicken() return ns.MyTitles(true) == CHICKEN end

-- The addon's icon: a chicken while you hold the title
function ns.AddonIcon() return ns.IsChicken() and ns.CHICKEN_ICON or ns.ADDON_ICON end

-- The minimap button's tooltip says so too (Minimap.lua calls it)
function ns.MinimapTooltip(tooltip)
    if ns.IsChicken() then tooltip:AddLine("Certified Chicken: you keep killing players far below your level.", 1, 0.3, 0.3, true) end
end

---------------------------------------------------------------------------
-- The banner on top of the fight list
---------------------------------------------------------------------------
local BANNER_W, BANNER_H, BANNER_H1 = 290, 50, 36 -- with the second line, without
local GOLD, RED, GREY = { 1, 0.82, 0 }, { 1, 0.3, 0.3 }, { 0.6, 0.6, 0.6 }
local banner

-- The tooltip: the ladder, best at the top, then the secret title you hold
local function AddTitleTooltip(core, special)
    GameTooltip:SetText("Titles")
    if core == CHICKEN then
        GameTooltip:AddLine(CHICKEN_TITLE.name, RED[1], RED[2], RED[3])
        GameTooltip:AddLine(CHICKEN_TITLE.desc, 1, 1, 1, true)
        GameTooltip:AddLine(" ")
    end
    for i = #CORE, 1, -1 do
        local t = CORE[i]
        if t.key == core then
            GameTooltip:AddDoubleLine(t.name, "you", GOLD[1], GOLD[2], GOLD[3], 1, 1, 1)
        else
            GameTooltip:AddLine(t.name, GREY[1], GREY[2], GREY[3])
        end
    end
    local t = special and Info(special)
    if t then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(t.name, GOLD[1], GOLD[2], GOLD[3])
        GameTooltip:AddLine(t.desc, 1, 1, 1, true)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Click for your stats.", 0.5, 0.5, 0.5)
end

local function Tint(r, g, b)
    local f = banner
    if not (f.NineSlice and f.NineSlice.SetBorderColor and ns.Try(f.NineSlice.SetBorderColor, f.NineSlice, r, g, b)) then
        if f.SetBackdropBorderColor then ns.Try(f.SetBackdropBorderColor, f, r, g, b) end
    end
    f.glow:SetColorTexture(1, 1, 1, 1)
    if not ns.Try(f.glow.SetGradient, f.glow, "HORIZONTAL", CreateColor(r, g, b, 0.35), CreateColor(r, g, b, 0)) then
        f.glow:SetColorTexture(r, g, b, 0.12)
    end
end

local function DrawBanner()
    if not banner then return end
    local core, special = ns.MyTitles(true)
    banner.coreKey, banner.specialKey = core, special -- for the tooltip
    local second
    if core == CHICKEN then
        banner.icon:SetTexture(ns.CHICKEN_ICON)
        banner.name:SetText(CHICKEN_TITLE.name)
        banner.name:SetTextColor(RED[1], RED[2], RED[3])
        Tint(RED[1], RED[2], RED[3])
    else
        local t = byKey[core or "passing"]
        banner.icon:SetTexture(ICONS .. t.icon)
        banner.name:SetText(t.name)
        local c = core and GOLD or GREY
        banner.name:SetTextColor(c[1], c[2], c[3])
        Tint(unpack(ns.THEME.copper))
        second = not core and "Go and fight someone." or special and ns.TitleText(special) or nil
    end
    banner.special:SetText(second or "")
    banner.special:SetShown(second ~= nil)
    banner:SetHeight(second and BANNER_H or BANNER_H1)
    -- the title beside the icon: just above its middle with a second line, else on it
    banner.name:ClearAllPoints()
    banner.name:SetPoint(second and "BOTTOMLEFT" or "LEFT", banner.icon, "RIGHT", 10, second and 1 or 0)
end

local function FlashBanner()
    if banner and banner:IsVisible() then banner.flash:Play() end
end

-- Puts the banner on the fight list. openStats: what a click does.
function ns.AttachTitleBanner(list, openStats)
    local made, b = ns.Try(CreateFrame, "Button", nil, list, ns.THEME.popup)
    if not made then
        b = CreateFrame("Button", nil, list)
        local bg = b:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0, 0, 0, 0.85)
    end
    banner = b
    b:SetSize(BANNER_W, BANNER_H)
    b:SetPoint("BOTTOM", list, "TOP", 16, -3)
    b:SetFrameLevel(list:GetFrameLevel() + 20)
    list:SetClampRectInsets(0, 0, BANNER_H, 0) -- the banner stays on screen too
    b.glow = b:CreateTexture(nil, "BORDER")
    b.glow:SetPoint("TOPLEFT", 4, -4)
    b.glow:SetPoint("BOTTOMLEFT", 4, 4)
    b.glow:SetWidth(180)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(26, 26)
    b.icon:SetPoint("LEFT", 10, 0)
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    local textW = BANNER_W - 10 - 26 - 10 - 10 -- the icon, gaps and the right edge
    b.name = b:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    b.name:SetWidth(textW)
    b.name:SetJustifyH("LEFT")
    b.name:SetWordWrap(false)
    b.special = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.special:SetPoint("TOPLEFT", b.name, "BOTTOMLEFT", 0, -3)
    b.special:SetWidth(textW)
    b.special:SetJustifyH("LEFT")
    b.special:SetWordWrap(false)
    b.special:SetTextColor(0.8, 0.72, 0.6)
    -- a gold flash when a title changes
    local flash = b:CreateTexture(nil, "OVERLAY")
    flash:SetAllPoints()
    flash:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 1)
    flash:SetBlendMode("ADD")
    flash:SetAlpha(0)
    b.flash = flash:CreateAnimationGroup()
    local up = b.flash:CreateAnimation("Alpha")
    up:SetFromAlpha(0)
    up:SetToAlpha(0.45)
    up:SetDuration(0.25)
    up:SetOrder(1)
    local down = b.flash:CreateAnimation("Alpha")
    down:SetFromAlpha(0.45)
    down:SetToAlpha(0)
    down:SetDuration(0.9)
    down:SetOrder(2)
    b:RegisterForClicks("LeftButtonUp")
    b:SetScript("OnClick", function() openStats() end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        AddTitleTooltip(self.coreKey, self.specialKey)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    DrawBanner()
end

---------------------------------------------------------------------------
-- A new title: said in chat, the banner flashes, friends are told
---------------------------------------------------------------------------
local function Gold(text) return "|cffffd100" .. text .. "|r" end

local function Announce(core, special)
    local now = core and (core .. "/" .. (special or "")) or nil
    local was = ns.db.titleSeen or "/"
    ns.db.titleSeen = now
    if not now or now == was then return end
    local oldCore, oldSpecial = strsplit("/", was)
    local flash
    if core ~= oldCore then
        if core == CHICKEN then
            ns.Print("you're a |cffff5050Certified Chicken|r now. Try someone your own level.")
        elseif oldCore == CHICKEN then
            ns.Print("you're no longer a Certified Chicken. Your title is " .. Gold(ns.TitleText(core)) .. ".")
        else
            ns.Print("your title is now " .. Gold(ns.TitleText(core)) .. ".")
        end
        flash = true
    end
    if special and special ~= oldSpecial then
        ns.Print("you earned a secret title: " .. Gold(ns.TitleText(special)) .. ". Hover over your title in /pm to see why.")
        flash = true
    end
    if flash then FlashBanner() end
end

-- After anything that can change your titles: a fight, a clear, the made-up fights
function ns.UpdateTitle()
    if not ns.db then return end
    local icon = ns.AddonIcon()
    if banner then banner:GetParent().portrait:SetTexture(icon) end
    if ns.SetMinimapIcon then ns.SetMinimapIcon(icon) end
    DrawBanner()
    Announce(ns.MyTitles())
    ns.CheckFriendsTitle() -- friends with Postmortem hear of a new title
end
