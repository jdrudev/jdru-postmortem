--[[ Jdru Postmortem: Widgets.lua

Shared window pieces: the window frame, pooled rows and the copy box. Colours
and templates come from ns.THEME (Core.lua).
]]

local _, ns = ...

-- A movable window with the game's own frame: f.portrait, f.head and f.sub (two
-- header lines), a close button and the options cog
function ns.CreatePanel(name, w, h, strata)
    local f = CreateFrame("Frame", name, UIParent, ns.THEME.window)
    f:SetSize(w, h)
    f:SetFrameStrata(strata or "HIGH")
    f:SetToplevel(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetTitle(ns.TITLE_VERSION)
    f.portrait = f.PortraitContainer.portrait
    local tint = ns.THEME.frameTint
    if tint and f.NineSlice and f.NineSlice.SetBorderColor then f.NineSlice:SetBorderColor(unpack(tint)) end
    f.head = f:CreateFontString(nil, "OVERLAY", GameFontNormalMed1 and "GameFontNormalMed1" or "GameFontNormal")
    f.head:SetPoint("TOPLEFT", 64, -28)
    f.head:SetWidth(w - 80)
    f.head:SetJustifyH("LEFT")
    f.head:SetWordWrap(false)
    f.sub = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.sub:SetPoint("TOPLEFT", f.head, "BOTTOMLEFT", 0, -3)
    f.sub:SetWidth(w - 80)
    f.sub:SetJustifyH("LEFT")
    f.sub:SetWordWrap(false)
    f:Hide()
    tinsert(UISpecialFrames, name) -- Escape closes it
    ns.HideInCombat(f) -- out of the way in a fight, back afterwards
    ns.AddOptionsCog(f)
    -- a glow behind the header, in the colour f.Glow is given
    local glow = f:CreateTexture(nil, "BACKGROUND", nil, 2)
    glow:SetPoint("TOPLEFT", 8, -22)
    glow:SetPoint("TOPRIGHT", -6, -22)
    glow:SetHeight(42)
    function f.Glow(r, g, b)
        glow:SetColorTexture(1, 1, 1, 1)
        if not ns.Try(glow.SetGradient, glow, "HORIZONTAL", CreateColor(r, g, b, 0.35), CreateColor(r, g, b, 0)) then
            glow:SetColorTexture(r, g, b, 0.15)
        end
    end
    f.Glow(unpack(ns.THEME.copper))
    return f
end

-- Fills a window below its header with a scrolling area: f.content,
-- f.contentWidth, f.SetFullWidth(w), f.Fit(draw), f.ScrollToTop(). w and h are
-- the window's size. Not a ScrollFrame: those measure their content, and
-- content that has held secret text has a secret size, which breaks the scroll bar.
local HEAD, FOOT = 68, 12

local function AddShade(f)
    local shade = f:CreateTexture(nil, "BORDER")
    shade:SetPoint("TOPLEFT", 8, -64)
    shade:SetPoint("BOTTOMRIGHT", -8, 8)
    shade:SetColorTexture(unpack(ns.THEME.shade))
end

function ns.AddScroll(f, h)
    AddShade(f)
    local view = h - HEAD - FOOT -- how much of the content shows
    local height, offset = 10, 0
    local clip = CreateFrame("Frame", nil, f)
    clip:SetClipsChildren(true)
    clip:EnableMouseWheel(true)
    f.content = CreateFrame("Frame", nil, clip)
    f.content:SetHeight(height)
    f.content:SetPoint("TOPLEFT", 0, 0)
    local full, gutter = f:GetWidth(), true -- gutter: room for the scroll bar
    local function SetWidths()
        f.contentWidth = full - (gutter and 50 or 28)
        f.content:SetWidth(f.contentWidth)
        clip:ClearAllPoints()
        clip:SetPoint("TOPLEFT", 14, -HEAD)
        clip:SetPoint("BOTTOMRIGHT", gutter and -32 or -14, FOOT)
    end
    SetWidths()
    local bar = CreateFrame("EventFrame", nil, f, ns.THEME.scrollBar)
    bar:SetPoint("TOPLEFT", clip, "TOPRIGHT", 8, 0)
    bar:SetPoint("BOTTOMLEFT", clip, "BOTTOMRIGHT", 8, 0)
    bar:SetHideIfUnscrollable(true)

    local function Range() return math.max(0, height - view) end
    local function Place()
        f.content:ClearAllPoints()
        f.content:SetPoint("TOPLEFT", 0, offset)
    end
    local function ScrollTo(y)
        offset = math.max(0, math.min(Range(), y))
        Place()
        bar:SetScrollPercentage(Range() > 0 and offset / Range() or 0, true)
    end
    bar:RegisterCallback("OnScroll", function(_, percent)
        offset = percent * Range()
        Place()
    end, f)
    clip:SetScript("OnMouseWheel", function(_, delta) ScrollTo(offset - delta * 44) end)

    function f.SetFullWidth(w)
        full = w
        SetWidths()
    end
    local function SetContentHeight(new)
        height = math.max(10, new)
        f.content:SetHeight(height)
        bar:SetVisibleExtentPercentage(math.min(1, view / height))
        bar:SetPanExtentPercentage(Range() > 0 and math.min(1, 44 / Range()) or 0)
        ScrollTo(offset)
    end
    -- draw() fills the content to f.contentWidth and returns its height. It runs
    -- again, wider, when everything fits and there's no scroll bar.
    function f.Fit(draw)
        gutter = true
        SetWidths()
        local drawn = draw()
        if drawn <= view then
            gutter = false
            SetWidths()
            drawn = draw()
        end
        SetContentHeight(drawn)
    end
    function f.ScrollToTop() ScrollTo(0) end
end

function ns.CreateButton(parent, text, w, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(w, 22)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
end

---------------------------------------------------------------------------
-- Rows. A pool's rows are reused each time the window redraws. Rows that draw
-- secret text must have their own pool: once a text has held a secret, its
-- measurements are secret too.
---------------------------------------------------------------------------
local ROW_H, ICON, VALUE_W = 22, 18, 84
local MIDDLE, SIDE_VALUE_W = 50, 64 -- two-sided rows: the time column, and each side's value

-- The height is set, so secret text never decides it
local function NewText(r, font, justify)
    local fs = r:CreateFontString(nil, "OVERLAY", font)
    fs:SetJustifyH(justify)
    fs:SetHeight(ROW_H)
    fs:SetWordWrap(false)
    return fs
end

local function NewRow(parent)
    local r = CreateFrame("Button", nil, parent)
    r.glow = r:CreateTexture(nil, "BACKGROUND", nil, 1) -- fades out from one side
    r.glow:SetPoint("TOPLEFT", 0, -1)
    r.glow:SetPoint("BOTTOMRIGHT", 0, 1)
    r.bar = r:CreateTexture(nil, "BACKGROUND", nil, 2)  -- how big a share this is
    local atlas = ns.THEME.meterBar -- the damage meter's own
    if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas) then
        r.bar:SetAtlas(atlas)
    else
        r.bar:SetTexture("Interface\\TargetingFrame\\UI-StatusBar")
    end
    r.edge = r:CreateTexture(nil, "BORDER")             -- a thin line at one end
    r.rim = r:CreateTexture(nil, "BORDER")              -- the icon's dark frame
    r.rim:SetColorTexture(0, 0, 0, 0.9)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.rim:SetPoint("TOPLEFT", r.icon, -1, 1)
    r.rim:SetPoint("BOTTOMRIGHT", r.icon, 1, -1)
    hooksecurefunc(r.icon, "Hide", function() r.rim:Hide() end)
    r.sub = NewText(r, "GameFontDisableSmall", "LEFT")
    r.lead = NewText(r, "GameFontHighlightSmall", "RIGHT")
    r.lead:SetTextColor(0.8, 0.72, 0.6)
    r.who = NewText(r, "GameFontHighlightSmall", "LEFT")
    r.name = NewText(r, "GameFontHighlight", "LEFT")
    r.value = NewText(r, "GameFontHighlightSmall", "RIGHT")
    r.hl = r:CreateTexture(nil, "HIGHLIGHT")
    r.hl:SetAllPoints()
    local c = ns.THEME.copper
    r.hl:SetColorTexture(c[1], c[2], c[3], 0.25)
    r:RegisterForClicks("LeftButtonUp")
    r:SetScript("OnEnter", function(self)
        if self.onEnter then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            self.onEnter(self)
            GameTooltip:Show()
        end
    end)
    r:SetScript("OnLeave", function(self)
        GameTooltip:Hide()
        if self.onLeave then self.onLeave(self) end
    end)
    r:SetScript("OnClick", function(self)
        if self.onClick then self.onClick(self) end
    end)
    return r
end

-- Colours a row from its near side: a soft glow and a thin edge
function ns.TintRow(r, cr, cg, cb, alpha)
    local side = r.side or "LEFT"
    r.glow:SetColorTexture(1, 1, 1, 1)
    local a, b = CreateColor(cr, cg, cb, alpha), CreateColor(cr, cg, cb, 0)
    if side == "RIGHT" then a, b = b, a end
    if not ns.Try(r.glow.SetGradient, r.glow, "HORIZONTAL", a, b) then r.glow:SetColorTexture(cr, cg, cb, alpha / 2) end
    r.glow:Show()
    r.edge:ClearAllPoints()
    r.edge:SetPoint("TOP" .. side, 0, -1)
    r.edge:SetPoint("BOTTOM" .. side, 0, 1)
    r.edge:SetWidth(2)
    r.edge:SetColorTexture(cr, cg, cb, 0.9)
    r.edge:Show()
end

-- A bar behind a row, like the game's damage meter, from its icon on. share: 0 to 1.
function ns.BarRow(r, cr, cg, cb, share, alpha)
    r.bar:ClearAllPoints()
    r.bar:SetPoint("TOPLEFT", r.start - 3, -1)
    r.bar:SetPoint("BOTTOMLEFT", r.start - 3, 1)
    r.bar:SetWidth(math.max(1, (r.width - r.start + 3) * math.max(0, math.min(1, share))))
    r.bar:SetVertexColor(cr, cg, cb, alpha)
    r.bar:Show()
end

-- An orange bar beside a row's time: it happened while you were CC'd
function ns.MarkHeld(r, sided)
    if not r.held then
        r.held = r:CreateTexture(nil, "ARTWORK")
        r.held:SetSize(3, ROW_H)
        r.held:SetColorTexture(1, 0.6, 0, 0.9)
    end
    r.held:ClearAllPoints()
    if not sided then
        r.held:SetPoint("LEFT", 45, 0)
    elseif r.side == "RIGHT" then
        r.held:SetPoint("LEFT", r, "LEFT", 4 - MIDDLE, 0)
    else
        r.held:SetPoint("LEFT", r, "RIGHT", 4, 0)
    end
    r.held:Show()
end

-- A + or - at a row's right end
function ns.RowFold(r, folded, onClick)
    local b = r.fold
    if not b then
        b = CreateFrame("Button", nil, r)
        b:SetSize(16, 16)
        b:SetPoint("RIGHT", -6, 0)
        r.fold = b
    end
    b:SetNormalTexture(folded and "Interface\\Buttons\\UI-PlusButton-Up" or "Interface\\Buttons\\UI-MinusButton-Up")
    b:SetScript("OnClick", onClick)
    b:Show()
end

function ns.CreatePool(parent, width)
    local pool, used = { rows = {} }, 0

    function pool.Reset()
        for i = 1, used do pool.rows[i]:Hide() end
        used = 0
    end

    function pool.SetWidth(w) width = w end

    -- Where a two-sided row's time column is: its left and right edges
    function pool.Middle()
        local left = (width - MIDDLE) / 2
        return left, left + MIDDLE
    end

    -- An empty row at y. Columns: lead (time), icon, name, value.
    -- layout: nil (no lead), "lead", or "left" / "right" for half a two-sided
    -- row. The halves mirror each other, with the lead between them.
    -- whoW: the width of a column before the icon for r.who, or nil.
    -- Returns the row and the y below it.
    function pool.Row(y, layout, whoW)
        used = used + 1
        local r = pool.rows[used] or NewRow(parent)
        pool.rows[used] = r
        local right = layout == "right"
        local sided = right or layout == "left"
        local w = sided and (width - MIDDLE) / 2 or width
        local start = layout == "lead" and 50 or 6
        local x = start + (whoW or 0)
        local valueW = sided and SIDE_VALUE_W or VALUE_W
        local near, far, sign = "LEFT", "RIGHT", 1
        if right then near, far, sign = "RIGHT", "LEFT", -1 end
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", right and (width - w) or 0, -y)
        r:SetSize(w, ROW_H)
        r:SetAlpha(1)
        r.side, r.width, r.start = near, w, x
        r.glow:Hide()
        r.bar:Hide()
        r.edge:Hide()
        r.rim:Show()
        if r.fold then r.fold:Hide() end
        if r.held then r.held:Hide() end
        r.sub:SetText("")
        r.icon:SetSize(ICON, ICON)
        r.value:SetTextColor(1, 1, 1)
        r.value:SetHeight(ROW_H)
        r.who:ClearAllPoints()
        r.who:SetPoint("LEFT", start, 0)
        r.who:SetWidth(math.max(1, (whoW or 0) - 6))
        r.who:SetText("")
        r.lead:ClearAllPoints()
        if sided then
            r.lead:SetPoint(near, r, far, 0, 0)
            r.lead:SetWidth(MIDDLE)
            r.lead:SetJustifyH("CENTER")
        else
            r.lead:SetPoint("LEFT", 0, 0)
            r.lead:SetWidth(44)
            r.lead:SetJustifyH("RIGHT")
        end
        r.icon:ClearAllPoints()
        r.icon:SetPoint(near, x * sign, 0)
        r.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        r.icon:Show()
        r.name:SetFontObject("GameFontHighlight")
        r.name:ClearAllPoints()
        r.name:SetPoint(near, (x + ICON + 6) * sign, 0)
        r.nameW = w - x - ICON - 6 - valueW - 8 -- kept, as measuring the text may give a secret
        r.name:SetSize(r.nameW, ROW_H)
        r.name:SetJustifyH(near)
        r.name:SetWordWrap(false)
        r.value:ClearAllPoints()
        r.value:SetPoint(far, -6 * sign, 0)
        r.value:SetWidth(valueW)
        r.value:SetJustifyH(far)
        r.lead:SetText("")
        r.name:SetText("")
        r.value:SetText("")
        r.hl:Show()
        r.onEnter, r.onLeave, r.onClick = nil, nil, nil
        r:Show()
        return r, y + ROW_H
    end

    -- A full-width line of text that wraps. Never give it secret text.
    function pool.Text(y, font, text)
        local r = pool.Row(y)
        r.icon:Hide()
        r.hl:Hide()
        r.name:SetFontObject(font)
        r.name:ClearAllPoints()
        r.name:SetPoint("TOPLEFT", 4, -3)
        r.name:SetSize(width - 8, 0) -- 0: as tall as its text
        r.name:SetWordWrap(true)
        r.name:SetText(text)
        local h = math.max(18, math.ceil(r.name:GetStringHeight() or 0) + 6)
        r:SetHeight(h)
        return r, y + h
    end

    return pool
end

---------------------------------------------------------------------------
-- A section's title on a copper band
---------------------------------------------------------------------------
local SECTION_H = 28

function ns.CreateSection(parent)
    local b = CreateFrame("Frame", nil, parent)
    b:SetHeight(SECTION_H)
    local c = ns.THEME.copper
    -- fades from clear at the ends to copper in the middle
    local function Fade(layer, alpha, from, to, flip)
        local t = b:CreateTexture(nil, layer)
        t:SetColorTexture(1, 1, 1, 1)
        local clear, full = CreateColor(c[1], c[2], c[3], 0), CreateColor(c[1], c[2], c[3], alpha)
        if flip then clear, full = full, clear end
        if not ns.Try(t.SetGradient, t, "HORIZONTAL", clear, full) then t:SetColorTexture(c[1], c[2], c[3], alpha / 2) end
        t:SetPoint("LEFT", b, from, 0, 0)
        t:SetPoint("RIGHT", b, to, 0, 0)
        return t
    end
    for _, half in ipairs({ { "LEFT", "CENTER", false }, { "CENTER", "RIGHT", true } }) do
        local band = Fade("BACKGROUND", 0.28, half[1], half[2], half[3])
        band:SetHeight(SECTION_H - 6)
        for _, y in ipairs({ 1, -1 }) do
            local line = Fade("BORDER", 1, half[1], half[2], half[3])
            line:SetHeight(1.5)
            line:ClearAllPoints()
            local edge = y == 1 and "TOP" or "BOTTOM"
            line:SetPoint(edge .. "LEFT", b, edge .. (half[1] == "CENTER" and "" or "LEFT"), 0, -3 * y)
            line:SetPoint(edge .. "RIGHT", b, edge .. (half[2] == "CENTER" and "" or "RIGHT"), 0, -3 * y)
        end
    end
    b.title = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    b.title:SetPoint("CENTER", 0, 0)

    -- Shows it at y and returns the y below it
    function b.Draw(y, width, text)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", 0, -y)
        b:SetWidth(width)
        b.title:SetText(text)
        return y + SECTION_H + 4
    end
    return b
end

---------------------------------------------------------------------------
-- A copy box (export, diagnostics), and a box to paste into (import)
---------------------------------------------------------------------------
local copyBox

-- done, optional: { label, fn(text) } turns it into a box to paste into, with a
-- button that hands fn what was pasted
function ns.ShowCopy(title, text, done)
    if not copyBox then
        local f = ns.CreatePanel("JdruPostmortemCopy", 520, 400, "DIALOG")
        f:SetPoint("CENTER", 0, 20)
        f.portrait:SetTexture(ns.ADDON_ICON)
        f.portrait:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        f.sub:SetText("Press Ctrl+C to copy.")
        AddShade(f)
        f.scroll = CreateFrame("ScrollFrame", nil, f, ns.THEME.scroll)
        f.scroll:SetPoint("TOPLEFT", 14, -HEAD)
        f.scroll:SetPoint("BOTTOMRIGHT", -32, FOOT)
        f.edit = CreateFrame("EditBox", nil, f.scroll)
        f.edit:SetMultiLine(true)
        f.edit:SetAutoFocus(false)
        f.edit:SetFontObject("ChatFontNormal")
        f.edit:SetWidth(470)
        f.edit:SetScript("OnEscapePressed", function() f:Hide() end)
        f.scroll:SetScrollChild(f.edit)
        -- clicking anywhere in the box puts the cursor in it
        f.scroll:EnableMouse(true)
        f.scroll:SetScript("OnMouseDown", function() f.edit:SetFocus() end)
        f.done = ns.CreateButton(f, "", 110, function()
            if f.onDone then ns.SafeCall(f.onDone, f.edit:GetText()) end
        end)
        f.done:SetPoint("TOPRIGHT", -14, -33)
        copyBox = f
    end
    local f = copyBox
    f.onDone = done and done[2]
    f.done:SetText(done and done[1] or "")
    f.done:SetShown(done ~= nil)
    f.head:SetWidth(done and 300 or 440)
    f.sub:SetText(done and "Paste it here with Ctrl+V." or "Press Ctrl+C to copy.")
    f.head:SetText(title)
    f.edit:SetText(text)
    f:Show()
    f:Raise()
    f.scroll:SetVerticalScroll(0)
    f.edit:SetFocus()
    f.edit:HighlightText()
end

function ns.HideCopy()
    if copyBox then copyBox:Hide() end
end
