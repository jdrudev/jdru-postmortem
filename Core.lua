--[[ Jdru Postmortem: Core.lua

Saved data, slash commands and Postmortem's own helpers. Shared.lua loads first
and gives the title, the safe helpers and the options page plumbing. Every file
gets ns as the second value of "...".

Secret values: in WoW Forever many combat values reach addons as "secrets". They
can be stored and drawn, but comparing or testing one is an error. Read anything
from the game through ns.Plain / ns.Tbl / ns.Call, which turn secrets into nil.
]]

local addonName, ns = ...

ns.DESCRIPTION = "When a fight with an enemy player ends, a small popup offers a breakdown: what they cast and what it did to you."

-- Killing players far below your level earns "Certified Chicken": the icon turns into a
-- chicken while you hold it, and each such kill clucks
ns.LOWBIE_GAP = 10  -- levels below you, at the time of the fight
ns.CHICKEN_ICON = "Interface\\Icons\\Spell_Magic_PolymorphChicken"
ns.CLUCK_SOUND = 546069 -- sound/creature/chicken/chickenwounda.ogg

ns.UNKNOWN_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"

-- The look: WoW Forever's copper, not Retail's or Classic's silver. The window
-- template uses Forever's own art; the rest is coloured copper here.
ns.THEME = {
    window = "PortraitFrameTemplate",
    scroll = "ScrollFrameTemplate",
    scrollBar = "MinimalScrollBar",
    popup = "TooltipBackdropTemplate", -- the popup after a fight: tooltip-shaped, so the tooltip's frame
    meterBar = "UI-HUD-CoolDownManager-Bar", -- an atlas
    copper = { 0.78, 0.49, 0.27 },
    shade = { 0, 0, 0, 0.35 }, -- behind the rows
    frameTint = nil,           -- { r, g, b } to colour the window border too
}

-- Saved per account. New settings go here; don't rename old ones, or players lose them.
local DEFAULTS = {
    toast = true,
    sound = true,
    cluck = true, -- a chicken's cluck when you kill a player far below your level
    shareTitle = true, -- friends with Postmortem see your title (Friends.lua)
    shareDeaths = true, -- and are told when a player kills you: who, and where
    friendTitles = true, -- a line in your chat when a friend with Postmortem earns a new title
    keep = 20, -- fights kept
    showMine = false, -- the fight window shows your attacks too
    minimap = true,
    minimapAngle = 225, -- degrees around the minimap: bottom-left, the usual spot for addon buttons
    minimapPinned = false,
}

---------------------------------------------------------------------------
-- Secrets, beyond Shared.lua's ns.Plain and ns.Call
---------------------------------------------------------------------------
function ns.IsSecret(v)
    return issecretvalue ~= nil and issecretvalue(v) == true
end

-- A table that's safe to look inside, or nil
function ns.Tbl(t)
    if ns.IsSecret(t) or type(t) ~= "table" then return nil end
    if issecrettable and issecrettable(t) then return nil end
    if canaccesstable and not canaccesstable(t) then return nil end
    return t
end

-- Calls a game function that may be missing or fail. Returns its first result,
-- which may be secret, or nil.
function ns.Raw(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, v = ns.Try(fn, ...)
    if ok then return v end
end

-- Recap -> what can't be saved: hidden spells and CC icons. Gone on /reload.
ns.live = setmetatable({}, { __mode = "k" })

---------------------------------------------------------------------------
-- Diagnostics: what the game let the addon see. /pm diag shows it.
---------------------------------------------------------------------------
function ns.Diag(key, value)
    if ns.db then ns.db.diag[key] = value end
end

function ns.DiagCount(key)
    if ns.db then ns.db.diag[key] = (tonumber(ns.db.diag[key]) or 0) + 1 end
end

---------------------------------------------------------------------------
-- Small display helpers
---------------------------------------------------------------------------
function ns.Num(n)
    if type(n) ~= "number" then return "?" end
    n = math.floor(n + 0.5)
    return BreakUpLargeNumbers and BreakUpLargeNumbers(n) or tostring(n)
end

function ns.ClassName(class)
    if not class then return "Enemy player" end
    return (LOCALIZED_CLASS_NAMES_MALE or {})[class] or (class:sub(1, 1) .. class:sub(2):lower())
end

function ns.ClassHex(class)
    local c = class and (CUSTOM_CLASS_COLORS or RAID_CLASS_COLORS or {})[class]
    if not c then return "ffffd100" end
    return string.format("ff%02x%02x%02x", c.r * 255, c.g * 255, c.b * 255)
end

function ns.SetClassIcon(tex, class)
    local atlas = class and ("classicon-" .. class:lower())
    tex:SetTexCoord(0, 1, 0, 1)
    if atlas and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas) then
        tex:SetAtlas(atlas)
    elseif class and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class] then
        tex:SetTexture("Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Classes")
        tex:SetTexCoord(unpack(CLASS_ICON_TCOORDS[class]))
    else
        tex:SetTexture(ns.ADDON_ICON)
    end
end

-- A class's colour as r, g, b; copper if it has none
function ns.ClassColor(class)
    local c = class and (CUSTOM_CLASS_COLORS or RAID_CLASS_COLORS or {})[class]
    if c then return c.r, c.g, c.b end
    return unpack(ns.THEME.copper)
end

-- A class icon inside text, or ""
function ns.ClassIconText(class)
    local atlas = class and ("classicon-" .. class:lower())
    if not (atlas and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas)) then return "" end
    return "|A:" .. atlas .. ":14:14|a "
end

-- Your damage to one enemy of a fight
function ns.DamageTo(recap, e)
    if e.mine then return e.mine end
    local total = 0 -- fights saved by an earlier version
    for _, sp in ipairs(recap.mySpells or {}) do
        if sp.target == e.name then total = total + sp.amount end
    end
    return total
end

-- "Bob", in class colour. A pet is "Bob (pet)".
function ns.EnemyName(e)
    return "|c" .. ns.ClassHex(e.class) .. (e.name or "?") .. (e.pet and " (pet)" or "") .. "|r"
end

-- "Level 42 Night Elf Priest", with whatever was readable
function ns.EnemyKind(e)
    local parts = {}
    if e.level then parts[#parts + 1] = "Level " .. e.level end
    if e.race then parts[#parts + 1] = e.race end
    parts[#parts + 1] = e.pet and "Pet" or ns.ClassName(e.class)
    return table.concat(parts, " ")
end

---------------------------------------------------------------------------
-- Saved data. ns.db is nil until ADDON_LOADED: don't read it when a file loads.
---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ns.RegisterEvents(ev, "ADDON_LOADED")
ev:SetScript("OnEvent", function(self, _, name)
    if name ~= addonName then return end
    self:UnregisterEvent("ADDON_LOADED")
    JdruPostmortemDB = JdruPostmortemDB or {}
    ns.db = JdruPostmortemDB
    for k, v in pairs(DEFAULTS) do
        if ns.db[k] == nil then ns.db[k] = v end
    end
    ns.db.recaps = ns.db.recaps or {}
    ns.db.folded = nil -- an earlier version's folded sections
    ns.db.toastPinned = nil -- the popup now moves in Edit Mode
    ns.db.rivals = ns.db.rivals or {} -- enemy GUID -> your record in fights no longer saved
    ns.db.attempts = ns.db.attempts or {} -- how the last fights' meter reads went
    -- start again on a new game build: what the game allows may have changed
    local build = select(2, GetBuildInfo())
    if not ns.db.diag or ns.db.diag.build ~= build then ns.db.diag = { build = build } end
end)

---------------------------------------------------------------------------
-- Slash command and key binding (Bindings.xml)
---------------------------------------------------------------------------
-- What the key binding and plain /postmortem do
function ns.Toggle()
    ns.ToggleList()
end

ns.COMMANDS = {
    { "/postmortem", "Opens or closes your fights (/pm for short)" },
    { "/pm test", "Shows a made-up fight, with a few more in your fight list. Your saved fights aren't touched" },
    { "/pm test chicken", "Made-up fights that earn the Certified Chicken title. Your saved fights aren't touched" },
    { "/pm test friend", "Shows a made-up friend dying where you stand" },
    { "/pm toast on, /pm toast off", "Turns the popup on or off" },
    { "/pm export", "Copies the open fight, or the last one, as JSON" },
    { "/pm import", "Shows a fight someone shared with you. It isn't saved" },
    { "/pm clear", "Removes all saved fights, rivals and stats" },
    { "/pm meter", "Turns the game's damage meter on, which Postmortem needs" },
    { "/pm nameplates", "Turns enemy nameplates on, so more enemy casts are seen" },
    { "/pm diag", "What the game lets the addon see, for bug reports" },
    { "/pm options", "Opens the options panel" },
}

SLASH_JDRUPOSTMORTEM1 = "/postmortem"
SLASH_JDRUPOSTMORTEM2 = "/pm"
SlashCmdList.JDRUPOSTMORTEM = function(msg)
    local cmd, rest = strtrim(msg or ""):lower():match("^(%S*)%s*(.-)$")
    if cmd == "" then
        ns.Toggle()
    elseif cmd == "test" and rest == "friend" then
        ns.TestFriend()
    elseif cmd == "test" then
        ns.Test(rest == "chicken")
    elseif cmd == "toast" then
        ns.db.toast = rest ~= "off"
        ns.Print(ns.db.toast and "popup on." or "popup off. /pm still opens your fights.")
    elseif cmd == "export" then
        ns.ShowExport(ns.ShownFight() or ns.db.recaps[1])
    elseif cmd == "import" then
        ns.ShowImport()
    elseif cmd == "diag" then
        if ns.WatchHiddenCasts then ns.WatchHiddenCasts() end -- from now until /reload
        ns.ShowDiag()
    elseif cmd == "clear" then
        wipe(ns.db.recaps)
        wipe(ns.db.rivals)
        ns.db.stats = nil
        wipe(ns.db.attempts)
        ns.db.diag = { build = ns.db.diag.build }
        ns.ClearWindows()
        ns.Print("all saved fights, rivals, stats and diagnostics removed.")
    elseif cmd == "meter" then
        ns.MeterButton()
    elseif cmd == "nameplates" then
        ns.NameplatesButton()
    elseif cmd == "options" then
        ns.OpenOptions()
    else
        for _, c in ipairs(ns.COMMANDS) do ns.Print(c[1] .. ": " .. c[2]) end
    end
end

BINDING_HEADER_JDRUPOSTMORTEM = ns.TITLE
BINDING_NAME_JDRUPOSTMORTEM_TOGGLE = "Toggle " .. ns.TITLE
