--[[ Shared.lua: the same file in every Jdru addon. Don't edit it in an addon:
change jdru-template/template/Shared.lua, then run jdru-template/sync.ps1.

Loaded first. Gives ns the addon's title, tagline, icon and version (read from
the .toc), the safe helpers, and the options page plumbing.
]]

local addonName, ns = ...

---------------------------------------------------------------------------
-- Errors. Nothing is caught silently while "Report all errors" is ticked on the
-- options page: every error ns.Try catches then goes to the error display (or
-- BugSack) with its stack. Never use a bare pcall; check.ps1 looks for one.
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

---------------------------------------------------------------------------
-- Who we are, from the .toc
---------------------------------------------------------------------------
local GetMetadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
local function Meta(field)
    local ok, v = ns.Try(GetMetadata, addonName, field)
    if ok and type(v) == "string" and v ~= "" then return v end
end

ns.TITLE = Meta("Title") or addonName
ns.TAGLINE = Meta("Notes") or ""
ns.ADDON_ICON = Meta("IconTexture") or "Interface\\Icons\\INV_Misc_QuestionMark"
ns.CHAT_PREFIX = "|cffffd100" .. ns.TITLE .. ":|r "

-- The release tag, e.g. "v0.1.0"; a local copy still has the packager's placeholder, so it's "dev"
do
    local version = Meta("Version")
    ns.VERSION = version and (version:find("@") and "dev" or "v" .. version:gsub("^v", "")) or nil
end
-- The title with the version after it, in grey
ns.TITLE_VERSION = ns.TITLE .. (ns.VERSION and "  |cff999999" .. ns.VERSION .. "|r" or "")

---------------------------------------------------------------------------
-- Safe helpers
---------------------------------------------------------------------------
-- Register events safely. Registering an event Forever doesn't have is an error,
-- so unknown ones are skipped. Returns how many were registered. The combat log
-- is protected and that error can't be caught: never pass it.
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

-- The same for one unit's events (UNIT_AURA, UNIT_HEALTH...): the game drops other
-- units' events before they reach Lua, which is far cheaper than filtering them.
function ns.RegisterUnitEvents(frame, unit, ...)
    local valid = C_EventUtils and C_EventUtils.IsEventValid
    local n = 0
    for i = 1, select("#", ...) do
        local e = select(i, ...)
        if (not valid or valid(e)) and ns.Try(frame.RegisterUnitEvent, frame, e, unit) then n = n + 1 end
    end
    return n
end

-- A value that's safe to compare or print: nil if the game keeps it secret
function ns.Plain(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

-- Calls a game function that may be missing, fail or return a secret value.
-- Returns its first result, or nil.
function ns.Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, v = ns.Try(fn, ...)
    if not ok then return nil end
    return ns.Plain(v)
end

function ns.Print(text) print(ns.CHAT_PREFIX .. text) end

-- Runs code whose failure must always be seen: another addon's (an LDB tooltip or
-- click, a callback), or a step of ours that something else mustn't wait on. If it
-- fails, the error and its stack go to the error handler, ticked or not, and this
-- addon carries on. Returns true if it ran without error.
function ns.SafeCall(fn, ...)
    if type(fn) ~= "function" then return false end
    return (Guarded(fn, ...))
end

---------------------------------------------------------------------------
-- Windows out of the way in combat: hidden when it starts, back when it ends.
-- Only for plain frames: a secure one can't be shown or hidden in combat.
---------------------------------------------------------------------------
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

---------------------------------------------------------------------------
-- Edit Mode. A frame the player places is moved while the game's Edit Mode is
-- open, in a pink box with "Addon: Part" through the middle: the game's own boxes
-- are blue (yellow when picked), so ours stand out as an addon's. Dragging works
-- only then; the addon saves where it was put.
--
-- A "Jdru addons" panel under the Edit Mode window has a tick box per Jdru addon
-- with such frames, to show or hide them there. It's our own frame anchored under
-- Blizzard's, never put inside it: addon frames in Edit Mode's own lists can taint
-- it. Every Jdru addon shares the panel through the global JdruEditMode; the
-- newest copy of this file builds it.
---------------------------------------------------------------------------
local EDIT_PANEL_VERSION = 1
local PINK = { 1, 0.4, 0.75 }
local SHORT_TITLE = (ns.TITLE:gsub("^Jdru ", ""))

local editMovers = {}   -- this addon's: { frame, opts, box, active, moving }
local editOpen = false  -- the game's Edit Mode is open

-- Whether this addon's frames show in Edit Mode: the panel's tick box, saved
local function EditShown()
    local saved = _G[SAVED]
    return not (type(saved) == "table" and saved.editModeHidden)
end

-- The box: Blizzard's Edit Mode art turned pink, else a plain pink edge
local function EditBox(frame, text)
    local made, box = ns.Try(CreateFrame, "Frame", nil, frame, "NineSliceCodeTemplate")
    if not made then box = CreateFrame("Frame", nil, frame) end
    box:SetPoint("TOPLEFT", -6, 6)
    box:SetPoint("BOTTOMRIGHT", 6, -6)
    box:SetFrameLevel(frame:GetFrameLevel() + 5)
    box:EnableMouse(false)
    local ok = false
    if NineSliceUtil and EditModeSystemSelectionLayout then
        -- the yellow "picked" art tints best; the blue one if it's missing
        for _, kit in ipairs({ "editmode-actionbar-selected", "editmode-actionbar-highlight" }) do
            if not ok and ns.Try(NineSliceUtil.ApplyLayout, box, EditModeSystemSelectionLayout, kit) then
                local corner = box.TopLeftCorner
                ok = corner ~= nil and corner.GetAtlas ~= nil and corner:GetAtlas() ~= nil
            end
        end
    end
    if ok then
        for _, r in ipairs({ box:GetRegions() }) do
            if r.SetVertexColor and r.GetObjectType and r:GetObjectType() == "Texture" then
                r:SetDesaturated(true)
                r:SetVertexColor(PINK[1], PINK[2], PINK[3])
            end
        end
    else
        local function Edge(a1, a2, w, h)
            local t = box:CreateTexture(nil, "OVERLAY")
            t:SetColorTexture(PINK[1], PINK[2], PINK[3], 0.9)
            t:SetPoint(a1); t:SetPoint(a2)
            if w then t:SetWidth(w) else t:SetHeight(h) end
        end
        Edge("TOPLEFT", "TOPRIGHT", nil, 2)
        Edge("BOTTOMLEFT", "BOTTOMRIGHT", nil, 2)
        Edge("TOPLEFT", "BOTTOMLEFT", 2)
        Edge("TOPRIGHT", "BOTTOMRIGHT", 2)
    end
    -- the name through the middle, on a dark band so it reads over any art
    local label = box:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    label:SetPoint("CENTER")
    label:SetText(text)
    local band = box:CreateTexture(nil, "ARTWORK")
    band:SetColorTexture(0, 0, 0, 0.65)
    band:SetPoint("TOPLEFT", label, "TOPLEFT", -6, 3)
    band:SetPoint("BOTTOMRIGHT", label, "BOTTOMRIGHT", 6, -3)
    box:Hide()
    return box
end

local function StopMove(m)
    if not m.moving then return end
    m.moving = nil
    m.frame:StopMovingOrSizing()
    if m.opts.onMoved then ns.SafeCall(m.opts.onMoved, m.frame) end
end

local function SetActive(m, on)
    if m.active == on then return end
    m.active = on
    if not on then StopMove(m) end
    m.box:SetShown(on)
    local fn = on and m.opts.onEnter or m.opts.onExit
    if fn then ns.SafeCall(fn, m.frame) end
end

local function UpdateMovers()
    local on = editOpen and EditShown()
    for _, m in ipairs(editMovers) do SetActive(m, on) end
end

-- The shared table: every Jdru addon's entry, and the newest panel code
local registry = _G.JdruEditMode
if type(registry) ~= "table" then
    registry = {}
    _G.JdruEditMode = registry
end
registry.addons = registry.addons or {}

local panel

local function PanelCheck(i)
    local b = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
    b:SetSize(26, 26)
    b.label = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    b.label:SetPoint("LEFT", b, "RIGHT", 4, 0)
    b:SetScript("OnClick", function(self) ns.SafeCall(self.entry.SetShown, self:GetChecked() and true or false) end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.entry.title)
        GameTooltip:AddLine("Show its frames in Edit Mode, to move them.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    panel.checks[i] = b
    return b
end

local function PanelShow()
    local host = EditModeManagerFrame
    if not host then return end
    if not panel then
        panel = CreateFrame("Frame", "JdruEditModePanel", UIParent)
        panel:SetClampedToScreen(true)
        panel:EnableMouse(true)
        local made = ns.Try(CreateFrame, "Frame", nil, panel, "DialogBorderTemplate")
        if not made then
            local bg = panel:CreateTexture(nil, "BACKGROUND")
            bg:SetAllPoints()
            bg:SetColorTexture(0, 0, 0, 0.8)
        end
        panel.title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        panel.title:SetPoint("TOPLEFT", 22, -16)
        panel.title:SetText("Jdru addons")
        panel.checks = {}
    end
    local names = {}
    for name in pairs(registry.addons) do names[#names + 1] = name end
    table.sort(names)
    local width = host:GetWidth()
    for i, name in ipairs(names) do
        local b = panel.checks[i] or PanelCheck(i)
        b.entry = registry.addons[name]
        b.label:SetText(name)
        b:SetChecked(b.entry.IsShown())
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", 20 + ((i - 1) % 2) * (width - 40) / 2, -36 - math.floor((i - 1) / 2) * 28)
        b:Show()
    end
    for i = #names + 1, #panel.checks do panel.checks[i]:Hide() end
    panel:SetFrameStrata(host:GetFrameStrata())
    panel:SetScale(host:GetScale())
    panel:SetSize(width, 52 + math.ceil(#names / 2) * 28)
    panel:ClearAllPoints()
    panel:SetPoint("TOP", host, "BOTTOM", 0, 2)
    panel:Show()
end

local function PanelHide()
    if panel then panel:Hide() end
end

if EDIT_PANEL_VERSION > (registry.version or 0) then
    registry.version, registry.Show, registry.Hide = EDIT_PANEL_VERSION, PanelShow, PanelHide
end

-- Makes frame movable in Edit Mode. opts, all optional:
--   part     what it is, after the addon's name in the box: "Popup" gives "Postmortem: Popup"
--   onEnter  (frame) Edit Mode opened with this addon ticked: show the frame to place
--   onExit   (frame) Edit Mode closed, or the addon unticked: back to normal
--   onMoved  (frame) the player let go of it: save where it is
-- The frame needs the mouse on. Its OnDragStart and OnDragStop are set here.
function ns.EditModeMover(frame, opts)
    local m = { frame = frame, opts = opts or {}, active = false }
    m.box = EditBox(frame, SHORT_TITLE .. (m.opts.part and (": " .. m.opts.part) or ""))
    frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self)
        if not m.active then return end
        m.moving = true
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
        self:StartMoving()
    end)
    frame:SetScript("OnDragStop", function() StopMove(m) end)
    frame:HookScript("OnHide", function() StopMove(m) end)
    editMovers[#editMovers + 1] = m
    registry.addons[SHORT_TITLE] = registry.addons[SHORT_TITLE] or {
        title = SHORT_TITLE,
        IsShown = EditShown,
        SetShown = function(on)
            if type(_G[SAVED]) ~= "table" then _G[SAVED] = {} end
            _G[SAVED].editModeHidden = (not on) or nil
            UpdateMovers()
        end,
    }
    if editOpen then SetActive(m, EditShown()) end
    return m
end

-- Is this addon's frame being placed in Edit Mode now?
function ns.IsEditing()
    return editOpen and EditShown()
end

if EventRegistry and EventRegistry.RegisterCallback then
    local owner = {}
    EventRegistry:RegisterCallback("EditMode.Enter", function()
        editOpen = true
        UpdateMovers()
        if #editMovers > 0 and registry.Show then ns.SafeCall(registry.Show) end
    end, owner)
    EventRegistry:RegisterCallback("EditMode.Exit", function()
        editOpen = false
        UpdateMovers()
        if registry.Hide then ns.SafeCall(registry.Hide) end
    end, owner)
end

---------------------------------------------------------------------------
-- Right-click menus, drawn like the hover tooltip (FOREVER.md). A menu's look
-- comes from its owner's menuMixin, so it's set only on frames of our own, never
-- on UIParent: that would restyle every addon's menus.
---------------------------------------------------------------------------
local TooltipMenuStyle = MenuStyleMixin and CreateFromMixins(MenuStyleMixin)
if TooltipMenuStyle then
    local inset = { left = 10, top = 10, right = 10, bottom = 10 }
    local padding = { width = 20, height = 0 }
    function TooltipMenuStyle:Generate()
        local ok, bg = ns.Try(self.AttachTemplate, self, "TooltipBackdropTemplate")
        if ok and bg then
            bg:SetAllPoints()
            bg:SetFrameLevel(self:GetFrameLevel()) -- under the menu's rows
        elseif MenuStyle1Mixin then
            MenuStyle1Mixin.Generate(self) -- the game's usual menu look
        end
    end
    function TooltipMenuStyle:GetInset() return inset end
    function TooltipMenuStyle:GetChildExtentPadding() return padding end
end

-- Stands in for UIParent as a menu's owner: shown whenever the UI is, never moved
local menuOwner = CreateFrame("Frame", nil, UIParent)
menuOwner:SetAllPoints()

-- Opens a right-click menu at the cursor. owner, optional, must be our own frame:
-- the menu closes when it hides. Returns the menu, or nil if the game has no menus.
function ns.ContextMenu(generator, owner)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then return nil end
    owner = owner or menuOwner
    owner.menuMixin = TooltipMenuStyle
    return MenuUtil.CreateContextMenu(owner, generator)
end

---------------------------------------------------------------------------
-- The options page, under Options > AddOns. Options.lua builds it and hands
-- the builder to ns.RegisterOptions; every way in goes through ns.OpenOptions.
---------------------------------------------------------------------------
local category, buildOptions

-- A line of text under anchor. Returns it, to anchor the next one.
function ns.OptionsText(parent, font, anchor, y, text)
    local fs = parent:CreateFontString(nil, "OVERLAY", font)
    fs:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, y)
    fs:SetPoint("RIGHT", parent, "RIGHT", -24, 0)
    fs:SetJustifyH("LEFT")
    fs:SetText(text)
    return fs
end

-- The top of the page: icon, title and version, tagline, and the description if
-- given. Returns the last line, to anchor what follows.
function ns.OptionsHeader(f, description)
    local icon = f:CreateTexture(nil, "ARTWORK")
    icon:SetSize(40, 40)
    icon:SetPoint("TOPLEFT", 16, -16)
    icon:SetTexture(ns.ADDON_ICON)
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", icon, "TOPRIGHT", 10, -2)
    title:SetText(ns.TITLE_VERSION)
    local tagline = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    tagline:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
    tagline:SetText(ns.TAGLINE)

    if description then return ns.OptionsText(f, "GameFontHighlight", icon, -14, description) end
    return icon
end

-- The "Report all errors" tick box (ETHOS 7). Every options page has it:
-- ns.RegisterOptions adds it. after: the line it goes under; without one it's
-- pinned to the bottom of the page. Returns the box and the note under it.
function ns.OptionsErrors(f, after)
    local b = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
    if after then
        b:SetPoint("TOPLEFT", after, "BOTTOMLEFT", 0, -16)
    else
        b:SetPoint("BOTTOMLEFT", 16, 36)
    end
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
    return b, note
end

-- build() returns the page's frame. It runs once, at login. Set f.last to the
-- page's last line: the page then scrolls when it's taller than the window, with
-- "Report all errors" under that line. Without it, the box is pinned to the bottom.
function ns.RegisterOptions(build) buildOptions = build end

-- Puts a page in a scrolling frame and returns that. Measured each time it shows,
-- from the page's top to the bottom of bottomOf: options text only, never secrets.
local function ScrollingPage(page, bottomOf)
    local outer = CreateFrame("Frame")
    local scroll = CreateFrame("ScrollFrame", nil, outer, "ScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 0, -4)
    scroll:SetPoint("BOTTOMRIGHT", -26, 4) -- room for the scroll bar
    page:SetSize(1, 1)
    scroll:SetScrollChild(page)
    local function Fit()
        local w = scroll:GetWidth()
        if w and w > 1 then page:SetWidth(w) end
        local top, bottom = page:GetTop(), bottomOf:GetBottom()
        if top and bottom then page:SetHeight(math.max(1, top - bottom + 16)) end
    end
    local function FitSoon()
        Fit()
        C_Timer.After(0, Fit) -- once text has wrapped to the new width
    end
    outer:SetScript("OnShow", FitSoon)
    scroll:HookScript("OnSizeChanged", FitSoon) -- hooked: the template has its own
    return outer
end

function ns.OpenOptions()
    if not category then return end
    if InCombatLockdown() then -- opening the panel is restricted in combat
        ns.Print("the options can't open in combat.")
        return
    end
    if Settings and Settings.OpenToCategory and category.GetID then
        Settings.OpenToCategory(category:GetID())
    elseif InterfaceOptionsFrame_OpenToCategory then
        InterfaceOptionsFrame_OpenToCategory(category)
        InterfaceOptionsFrame_OpenToCategory(category) -- the old panel needs it twice
    end
end

-- The cog every window has (not tooltip-like frames): left of the close button,
-- or in the top-right corner without one. Opens the options page. Returns it.
local COG_ATLASES = { "QuestLog-icon-setting", "GM-icon-settings", "mechagon-projects" }
local COG_FILE = "Interface\\WorldMap\\Gear_64Grey"

local function SetCog(tex)
    if C_Texture and C_Texture.GetAtlasInfo then
        for _, atlas in ipairs(COG_ATLASES) do
            if C_Texture.GetAtlasInfo(atlas) then
                tex:SetAtlas(atlas)
                return
            end
        end
    end
    tex:SetTexture(COG_FILE)
end

function ns.AddOptionsCog(frame)
    local cog = CreateFrame("Button", nil, frame)
    cog:SetSize(16, 16)
    local close = frame.CloseButton
    if close then
        cog:SetPoint("RIGHT", close, "LEFT", -2, 0)
        cog:SetFrameLevel(close:GetFrameLevel())
    else
        cog:SetPoint("TOPRIGHT", -8, -6)
    end
    local icon = cog:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints()
    SetCog(icon)
    local glow = cog:CreateTexture(nil, "HIGHLIGHT")
    glow:SetAllPoints()
    SetCog(glow)
    glow:SetBlendMode("ADD")
    glow:SetAlpha(0.5)
    cog:SetScript("OnMouseDown", function() icon:SetPoint("TOPLEFT", 1, -1) end)
    cog:SetScript("OnMouseUp", function() icon:SetAllPoints() end)
    cog:SetScript("OnClick", function() ns.OpenOptions() end)
    cog:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Options")
        GameTooltip:Show()
    end)
    cog:SetScript("OnLeave", GameTooltip_Hide)
    return cog
end

local optionsEvents = CreateFrame("Frame")
ns.RegisterEvents(optionsEvents, "PLAYER_LOGIN")
optionsEvents:SetScript("OnEvent", function(self)
    self:UnregisterAllEvents()
    if not buildOptions then return end
    local ok = ns.SafeCall(function()
        local page, panel = buildOptions(), nil
        if page.last then
            local _, note = ns.OptionsErrors(page, page.last)
            panel = ScrollingPage(page, note)
        else
            ns.OptionsErrors(page)
            panel = page
        end
        panel.name = ns.TITLE
        if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
            category = Settings.RegisterCanvasLayoutCategory(panel, ns.TITLE)
            Settings.RegisterAddOnCategory(category)
        elseif InterfaceOptions_AddCategory then
            InterfaceOptions_AddCategory(panel)
            category = panel
        end
    end)
    if not ok then ns.Print("couldn't add the options page.") end
end)
