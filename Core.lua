--[[ Jdru Postmortem: Core.lua

The shared table (ns), safe helpers, saved data and slash commands. Every file
gets ns as the second value of "...".

Secret values: in WoW Forever many combat values reach addons as "secrets". They
can be stored and drawn, but comparing or testing one is an error. Read anything
from the game through ns.Plain / ns.Tbl / ns.Call, which turn secrets into nil.
]]

local addonName, ns = ...

---------------------------------------------------------------------------
-- Errors (ETHOS 7), copied from jdru-template/template/Shared.lua until this addon
-- moves to Shared.lua. Nothing is caught silently while "Report all errors" is
-- ticked on the options page: every error ns.Try catches then goes to the error
-- display (or BugSack) with its stack. Never use a bare pcall.
---------------------------------------------------------------------------
-- The saved table, found by name so this works before and without ns.db. A -dev copy
-- saves under the same name as the release.
local SAVED = (addonName:gsub("%-dev$", "")) .. "DB"

function ns.ReportingErrors()
    local saved = _G[SAVED]
    return type(saved) == "table" and saved.reportErrors == true
end

function ns.SetReportingErrors(on)
    if type(_G[SAVED]) ~= "table" then _G[SAVED] = {} end
    _G[SAVED].reportErrors = on and true or nil
end

-- Runs inside the error, so the error handler sees the whole stack
local function Report(err)
    geterrorhandler()(err)
    return err
end

-- Whether xpcall passes arguments on (retail's does); if not, they're wrapped
local XPCALL_ARGS = select(2, xpcall(function(v) return v end, Report, true)) == true

local function Guarded(fn, ...)
    if XPCALL_ARGS then return xpcall(fn, Report, ...) end
    local n, args = select("#", ...), { ... }
    return xpcall(function() return fn(unpack(args, 1, n)) end, Report)
end

-- pcall, for a call that may fail (a secret value, a missing function, a blocked
-- action): returns true and its results, or false and the error. With reporting on,
-- the error is reported too. With it off it's a plain pcall, cheap in busy code.
function ns.Try(fn, ...)
    if not ns.ReportingErrors() then return pcall(fn, ...) end
    return Guarded(fn, ...)
end

-- Runs code whose failure must always be seen: another addon's (a callback), or a
-- step of ours that something else mustn't wait on. If it fails, the error and its
-- stack go to the error handler, ticked or not, and this addon carries on. Returns
-- true if it ran without error.
function ns.SafeCall(fn, ...)
    if type(fn) ~= "function" then return false end
    return (Guarded(fn, ...))
end

-- The "Report all errors" tick box, at the bottom of the options page
function ns.OptionsErrors(f)
    local b = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
    b:SetPoint("BOTTOMLEFT", 16, 36)
    local label = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    label:SetPoint("LEFT", b, "RIGHT", 6, 0)
    label:SetText("Report all errors")
    b:SetHitRectInsets(0, -label:GetStringWidth() - 6, 0, 0)
    local note = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    note:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -4)
    note:SetPoint("RIGHT", f, "RIGHT", -24, 0)
    note:SetJustifyH("LEFT")
    note:SetText("For finding bugs. Shows every error this addon catches, even harmless ones, in BugSack or with /console scriptErrors 1.")
    b:SetScript("OnShow", function(self) self:SetChecked(ns.ReportingErrors()) end)
    b:SetScript("OnClick", function(self) ns.SetReportingErrors(self:GetChecked()) end)
    return b
end

ns.TITLE = "Jdru Postmortem"
ns.TAGLINE = "After a PvP fight, see what the enemy used on you."
ns.DESCRIPTION = "When a fight with an enemy player ends, a small popup offers a breakdown: what they cast and what it did to you."
ns.ADDON_ICON = "Interface\\Icons\\Ability_Butcher_Exsanguination" -- keep in step with the .toc IconTexture

-- Killing players far below your level earns "Certified Chicken": the icon turns into a
-- chicken while you hold it, and each such kill clucks
ns.LOWBIE_GAP = 10  -- levels below you, at the time of the fight
ns.CHICKEN_ICON = "Interface\\Icons\\Spell_Magic_PolymorphChicken"
ns.CLUCK_SOUND = 546069 -- sound/creature/chicken/chickenwounda.ogg
ns.CHAT_PREFIX = "|cffffd100" .. ns.TITLE .. ":|r "

-- The release tag from the .toc, e.g. "v0.2.0"; a local copy still has the packager's
-- placeholder, so it's "dev"
do
    local version = C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(addonName, "Version")
    ns.VERSION = type(version) == "string" and (version:find("@") and "dev" or "v" .. version:gsub("^v", "")) or nil
end
-- The title with the version after it, in grey
ns.TITLE_VERSION = ns.TITLE .. (ns.VERSION and "  |cff999999" .. ns.VERSION .. "|r" or "")

ns.UNKNOWN_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"

-- The look: WoW Forever's copper, not Retail's or Classic's silver. The window
-- template uses Forever's own art; the rest is coloured copper here.
ns.THEME = {
    window = "PortraitFrameTemplate",
    scroll = "ScrollFrameTemplate",
    scrollBar = "MinimalScrollBar",
    meterBar = "UI-HUD-CoolDownManager-Bar", -- an atlas
    background = "Interface\\FrameGeneral\\UI-Background-Rock",
    edge = "Interface\\Tooltips\\UI-Tooltip-Border",
    copper = { 0.78, 0.49, 0.27 },
    shade = { 0, 0, 0, 0.35 }, -- behind the rows
    frameTint = nil,           -- { r, g, b } to colour the window border too
}

-- Saved per account. New settings go here; don't rename old ones, or players lose them.
local DEFAULTS = {
    toast = true,
    sound = true,
    cluck = true, -- a chicken's cluck when you kill a player far below your level
    keep = 20, -- fights kept
    showMine = false, -- the fight window shows your attacks too
    minimap = true,
    minimapAngle = 225, -- degrees around the minimap: bottom-left, the usual spot for addon buttons
    minimapPinned = false,
    toastPinned = false,
}

---------------------------------------------------------------------------
-- Safe helpers
---------------------------------------------------------------------------
-- Register events safely. Registering an event Forever doesn't have is an error,
-- so unknown ones are skipped. Returns how many were registered. The raw combat log
-- events are protected and that error can't be caught: never pass them.
-- (Reference copies: the new-wow-addon skill's template/Core.lua.)
function ns.RegisterEvents(frame, ...)
    local valid = C_EventUtils and C_EventUtils.IsEventValid
    local n = 0
    for i = 1, select("#", ...) do
        local e = select(i, ...)
        if valid then
            if valid(e) then frame:RegisterEvent(e); n = n + 1 end
        elseif ns.Try(frame.RegisterEvent, frame, e) then
            n = n + 1
        end
    end
    return n
end

-- The same for one unit's events: the game drops other units' events before they
-- reach Lua, which is far cheaper than filtering them
function ns.RegisterUnitEvents(frame, unit, ...)
    local valid = C_EventUtils and C_EventUtils.IsEventValid
    local n = 0
    for i = 1, select("#", ...) do
        local e = select(i, ...)
        if (not valid or valid(e)) and ns.Try(frame.RegisterUnitEvent, frame, e, unit) then n = n + 1 end
    end
    return n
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
    local ok, v = ns.Try(fn, ...)
    if ok then return v end
end

-- The same, with a secret result turned into nil
function ns.Call(fn, ...) return ns.Plain(ns.Raw(fn, ...)) end

function ns.Print(text) print(ns.CHAT_PREFIX .. text) end

-- Windows out of the way in combat: hidden when it starts, back when it ends.
-- Only for plain frames: a secure one can't be shown or hidden in combat. (The popup
-- has its own: ns.HoldToast and ns.ReturnToast, which wait for the fight's own toast.)
local combatWatched, combatHidden = {}, {}
ns.HidingForCombat = false -- true while windows are being hidden for combat: OnHide handlers check it

-- Watch a window. onRestore(frame), optional, reopens it instead of frame:Show(), and
-- may choose not to. A window opened during combat stays open.
function ns.HideInCombat(frame, onRestore)
    if combatWatched[frame] then return end
    combatWatched[frame] = onRestore or true
    frame:HookScript("OnShow", function(self) combatHidden[self] = nil end) -- opened again: not tucked away
end

local combatEvents = CreateFrame("Frame")
ns.RegisterEvents(combatEvents, "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED")
combatEvents:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_DISABLED" then
        ns.HidingForCombat = true
        for f in pairs(combatWatched) do
            if f:IsShown() then
                ns.Try(f.Hide, f)
                combatHidden[f] = true
            end
        end
        ns.HidingForCombat = false
        return
    end
    for f in pairs(combatHidden) do
        combatHidden[f] = nil
        local restore = combatWatched[f]
        if not f:IsShown() then
            if type(restore) == "function" then ns.SafeCall(restore, f) else f:Show() end
        end
    end
end)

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
    { "/pm test", "Shows a made-up fight" },
    { "/pm test chicken", "Made-up fights that earn the Certified Chicken title. Your saved fights aren't touched" },
    { "/pm toast on, /pm toast off", "Turns the popup on or off" },
    { "/pm move", "Shows the popup so you can drag it" },
    { "/pm export", "Copies the open fight, or the last one, as JSON" },
    { "/pm clear", "Removes all saved fights, rivals and stats" },
    { "/pm meter", "Turns the game's damage meter on, which Postmortem needs" },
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
        ns.Test(rest == "chicken")
    elseif cmd == "toast" then
        ns.db.toast = rest ~= "off"
        ns.Print(ns.db.toast and "popup on." or "popup off. /pm still opens your fights.")
    elseif cmd == "move" then
        ns.PlaceToast()
    elseif cmd == "export" then
        ns.ShowExport(ns.ShownFight() or ns.db.recaps[1])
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
    elseif cmd == "options" then
        ns.OpenOptions()
    else
        for _, c in ipairs(ns.COMMANDS) do ns.Print(c[1] .. ": " .. c[2]) end
    end
end

BINDING_HEADER_JDRUPOSTMORTEM = ns.TITLE
BINDING_NAME_JDRUPOSTMORTEM_TOGGLE = "Toggle " .. ns.TITLE
