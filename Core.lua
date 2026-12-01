--[[ Jdru Postmortem: Core.lua

The shared table (ns), safe helpers, saved data and slash commands. Every file
gets ns as the second value of "...".

Secret values: in WoW Forever many combat values reach addons as "secrets". They
can be stored and drawn, but comparing or testing one is an error. Read anything
from the game through ns.Plain / ns.Tbl / ns.Call, which turn secrets into nil.
]]

local addonName, ns = ...

ns.TITLE = "Jdru Postmortem"
ns.TAGLINE = "After a PvP fight, see what the enemy used on you."
ns.DESCRIPTION = "When a fight with an enemy player ends, a small popup offers a breakdown: what they hit you with, what they cast, how long you were controlled, and the combat log."
ns.ADDON_ICON = "Interface\\Icons\\Ability_Rogue_FeignDeath" -- keep in step with the .toc IconTexture
ns.CHAT_PREFIX = "|cffffd100" .. ns.TITLE .. ":|r "
ns.UNKNOWN_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"

-- Saved per account. New settings go here; don't rename old ones, or players lose them.
local DEFAULTS = {
    toast = true,
    sound = true,
    keep = 20, -- fights kept
}

---------------------------------------------------------------------------
-- Safe helpers
---------------------------------------------------------------------------
-- Register events safely. Registering an event Forever doesn't have is an error,
-- so unknown ones are skipped. The raw combat log events are protected and that
-- error can't be caught: never pass them.
function ns.RegisterEvents(frame, ...)
    local valid = C_EventUtils and C_EventUtils.IsEventValid
    for i = 1, select("#", ...) do
        local e = select(i, ...)
        if not valid or valid(e) then pcall(frame.RegisterEvent, frame, e) end
    end
end

function ns.IsSecret(v)
    return issecretvalue ~= nil and issecretvalue(v) == true
end

-- A value that's safe to compare or print: nil if the game keeps it secret
function ns.Plain(v)
    if ns.IsSecret(v) then return nil end
    return v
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
    local ok, v = pcall(fn, ...)
    if ok then return v end
end

-- The same, with a secret result turned into nil
function ns.Call(fn, ...) return ns.Plain(ns.Raw(fn, ...)) end

function ns.Print(text) print(ns.CHAT_PREFIX .. text) end

-- Recap -> what can't be saved: casts, CC icons and combat log lines. Gone on /reload.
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
    -- start again on a new game build: what the game allows may have changed
    local build = select(2, GetBuildInfo())
    if not ns.db.diag or ns.db.diag.build ~= build then ns.db.diag = { build = build } end
end)

---------------------------------------------------------------------------
-- Slash command and key binding (Bindings.xml)
---------------------------------------------------------------------------
-- What the key binding and plain /postmortem do
function ns.Toggle()
    ns.ToggleWindow()
end

ns.COMMANDS = {
    { "/postmortem", "Opens or closes the last fight (/pm for short)" },
    { "/pm test", "Shows a made-up fight" },
    { "/pm toast on, /pm toast off", "Turns the popup on or off" },
    { "/pm export, /pm export csv", "Copies the last fight as JSON or CSV" },
    { "/pm clear", "Removes all saved fights" },
    { "/pm diag", "What the game lets the addon see, for bug reports" },
    { "/pm options", "Opens the options panel" },
}

SLASH_JDRUPOSTMORTEM1 = "/postmortem"
SLASH_JDRUPOSTMORTEM2 = "/pm"
SlashCmdList.JDRUPOSTMORTEM = function(msg)
    local cmd, rest = strtrim(msg or ""):lower():match("^(%S*)%s*(.-)$")
    if cmd == "" then
        ns.Toggle()
    elseif cmd == "test" then
        ns.Test()
    elseif cmd == "toast" then
        ns.db.toast = rest ~= "off"
        ns.Print(ns.db.toast and "popup on." or "popup off. /pm still opens the last fight.")
    elseif cmd == "export" then
        ns.ShowExport(ns.db.recaps[1], rest:find("csv") and "csv" or "json")
    elseif cmd == "diag" then
        ns.ShowDiag()
    elseif cmd == "clear" then
        wipe(ns.db.recaps)
        ns.HideWindow()
        ns.Print("all saved fights removed.")
    elseif cmd == "options" then
        ns.OpenOptions()
    else
        for _, c in ipairs(ns.COMMANDS) do ns.Print(c[1] .. ": " .. c[2]) end
    end
end

BINDING_HEADER_JDRUPOSTMORTEM = ns.TITLE
BINDING_NAME_JDRUPOSTMORTEM_TOGGLE = "Toggle " .. ns.TITLE
