--[[ Jdru Postmortem: Widgets.lua

Shared window pieces: the dark panel, pooled rows and a bar of filter buttons.
]]

local _, ns = ...

-- A movable dark panel with a title and close button
function ns.CreatePanel(name, w, h, strata)
    local f = CreateFrame("Frame", name, UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetSize(w, h)
    f:SetFrameStrata(strata or "HIGH")
    f:SetToplevel(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    ns.SetPanelBackdrop(f, 24, 7)
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.title:SetPoint("TOPLEFT", 18, -16)
    f.sub = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.sub:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -4)
    f.sub:SetWidth(w - 36)
    f.sub:SetJustifyH("LEFT")
    f.sub:SetWordWrap(false)
    f.close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    f.close:SetPoint("TOPRIGHT", -4, -4)
    f:Hide()
    if name then tinsert(UISpecialFrames, name) end -- Escape closes it
    return f
end

function ns.SetPanelBackdrop(f, edge, inset)
    if not f.SetBackdrop then return end
    f:SetBackdrop({
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = true, tileSize = 32, edgeSize = edge,
        insets = { left = inset, right = inset, top = inset, bottom = inset },
    })
end

function ns.CreateButton(parent, text, w, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(w, 20)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
end

---------------------------------------------------------------------------
-- Rows. A pool's rows are reused each time the window redraws. Rows that draw
-- secret text must have their own pool: once a text has held a secret, its
-- measurements are secret too.
---------------------------------------------------------------------------
local ROW_H, ICON = 22, 18

local function NewRow(parent)
    local r = CreateFrame("Button", nil, parent)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(ICON, ICON)
    r.lead = r:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    r.lead:SetJustifyH("RIGHT")
    r.lead:SetPoint("LEFT", 0, 0)
    r.lead:SetWidth(44)
    r.lead:SetWordWrap(false)
    r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    r.name:SetJustifyH("LEFT")
    r.name:SetWordWrap(false)
    r.tag = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    r.tag:SetJustifyH("LEFT")
    r.tag:SetWordWrap(false)
    r.value = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.value:SetJustifyH("RIGHT")
    r.value:SetPoint("RIGHT", -4, 0)
    r.value:SetWidth(110)
    r.value:SetWordWrap(false)
    r.hl = r:CreateTexture(nil, "HIGHLIGHT")
    r.hl:SetAllPoints()
    r.hl:SetColorTexture(1, 1, 1, 0.08)
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r:SetScript("OnEnter", function(self)
        if self.onEnter then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            self.onEnter(self)
            GameTooltip:Show()
        end
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    r:SetScript("OnClick", function(self, button)
        if self.onClick then self.onClick(self, button) end
    end)
    return r
end

function ns.CreatePool(parent, width)
    local pool, used = { rows = {} }, 0

    function pool.Reset()
        for i = 1, used do pool.rows[i]:Hide() end
        used = 0
    end

    -- An empty row at y. Columns: lead (time), icon, name, tag, value.
    -- Returns the row and the y below it.
    function pool.Row(y, withLead)
        used = used + 1
        local r = pool.rows[used] or NewRow(parent)
        pool.rows[used] = r
        local x = withLead and 50 or 2
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 0, -y)
        r:SetSize(width, ROW_H)
        r:SetAlpha(1)
        r.icon:ClearAllPoints()
        r.icon:SetPoint("LEFT", x, 0)
        r.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        r.icon:Show()
        r.name:SetFontObject("GameFontHighlight")
        r.name:ClearAllPoints()
        r.name:SetPoint("LEFT", x + ICON + 6, 0)
        r.name:SetWidth(150)
        r.name:SetWordWrap(false)
        r.tag:ClearAllPoints()
        r.tag:SetPoint("LEFT", x + ICON + 162, 0)
        r.tag:SetWidth(110)
        r.tag:SetTextColor(0.6, 0.8, 1)
        r.lead:SetText("")
        r.name:SetText("")
        r.tag:SetText("")
        r.value:SetText("")
        r.hl:Show()
        r.onEnter, r.onClick = nil, nil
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
        r.name:SetWidth(width - 8)
        r.name:SetWordWrap(true)
        r.name:SetText(text)
        local h = math.max(18, math.ceil(r.name:GetStringHeight() or 0) + 6)
        r:SetHeight(h)
        return r, y + h
    end

    return pool
end

---------------------------------------------------------------------------
-- A bar of buttons that wraps. items: { { text, selected, onClick } }
---------------------------------------------------------------------------
local BTN_W, BTN_H, GAP = 92, 20, 4

function ns.CreateBar(parent, width)
    local bar = CreateFrame("Frame", nil, parent)
    bar:SetSize(width, 1)
    bar.buttons = {}
    local perRow = math.max(1, math.floor((width + GAP) / (BTN_W + GAP)))

    -- Shows these buttons and returns the bar's height
    function bar.Set(items)
        for _, b in ipairs(bar.buttons) do b:Hide() end
        for i, item in ipairs(items) do
            local b = bar.buttons[i]
            if not b then
                b = ns.CreateButton(bar, "", BTN_W, nil)
                b:SetNormalFontObject("GameFontNormalSmall")
                b:SetHighlightFontObject("GameFontHighlightSmall")
                b:SetPoint("TOPLEFT", ((i - 1) % perRow) * (BTN_W + GAP), -math.floor((i - 1) / perRow) * (BTN_H + GAP))
                bar.buttons[i] = b
            end
            b:SetText(item[1])
            if item[2] then b:LockHighlight() else b:UnlockHighlight() end
            b:SetScript("OnClick", item[3])
            b:Show()
        end
        local h = math.ceil(#items / perRow) * (BTN_H + GAP)
        bar:SetHeight(math.max(1, h))
        return h
    end

    return bar
end

---------------------------------------------------------------------------
-- A copy box (export, diagnostics)
---------------------------------------------------------------------------
local copyBox

function ns.ShowCopy(title, text, buttons)
    if not copyBox then
        local f = ns.CreatePanel("JdruPostmortemCopy", 520, 400, "DIALOG")
        f:SetPoint("CENTER", 0, 20)
        f.sub:SetText("Press Ctrl+C to copy.")
        f.bar = ns.CreateBar(f, 300)
        f.bar:SetPoint("BOTTOMLEFT", 18, 14)
        f.scroll = CreateFrame("ScrollFrame", "JdruPostmortemCopyScroll", f, "UIPanelScrollFrameTemplate")
        f.scroll:SetPoint("TOPLEFT", 18, -56)
        f.scroll:SetPoint("BOTTOMRIGHT", -38, 44)
        f.edit = CreateFrame("EditBox", nil, f.scroll)
        f.edit:SetMultiLine(true)
        f.edit:SetAutoFocus(false)
        f.edit:SetFontObject("ChatFontNormal")
        f.edit:SetWidth(460)
        f.edit:SetScript("OnEscapePressed", function() f:Hide() end)
        f.scroll:SetScrollChild(f.edit)
        copyBox = f
    end
    copyBox.title:SetText(title)
    copyBox.edit:SetText(text)
    copyBox.bar.Set(buttons or {})
    copyBox:Show()
    copyBox:Raise()
    copyBox.edit:SetFocus()
    copyBox.edit:HighlightText()
end
