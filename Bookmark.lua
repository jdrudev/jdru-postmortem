--[[ Bookmark.lua: the same file in every Jdru addon that has bookmark tabs. Don't
edit it in an addon: change jdru-template/patterns/Bookmark.lua, then run sync.ps1.

Bookmark tabs: 32px icons on the classic spellbook tab art, hanging off a window's
left or right edge, like the game's own side tabs. The open one glows with the
spellbook's selected-tab art, turned to face the window. Seen in game (ClassCodex).

To use it: copy this file unchanged, add it to the .toc before the files that make
tabs, then:
    local tab = ns.CreateBookmark(window, "RIGHT", onClick)
    tab:SetPoint("LEFT", window, "TOPRIGHT", 0, -110)  -- the next one 50 lower
    tab.icon:SetTexture(icon)  -- or SetAtlas
    tab.label, tab.hint = "Title", "A line under it"
    tab:SetSelected(true)      -- lit while its page is open
The tooltip: .label in .labelColor ({ r, g, b }, the game's gold if unset), then
.hint in white. .hint may be a function returning the line, or nil for none.

Optional: ns.BookmarkTooltip(tab, tooltip) adds lines after the label (ClassCodex
names itself under every button's title this way).
]]

local _, ns = ...

local GOLD = { 1, 0.82, 0 }

-- The native spellbook's selected-tab art. It's drawn for tabs on top of the
-- page, so it's turned a quarter for the open side to face the window.
-- inset: how far the open side sits inside the icon. nil if the art is missing.
local GLOW_ATLASES = { { "spellbook-Tab-Frame-Glow-C60", 1 }, { "spellbook-Tab-Frame-glow-gradient-C60", 0 } }
local function AddGlow(b, side, atlas, inset)
    local info = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas)
    local file = info and (info.file or info.filename)
    if not file then return nil end
    local l, r, t, bot = info.leftTexCoord, info.rightTexCoord, info.topTexCoord, info.bottomTexCoord
    local tex = b:CreateTexture(nil, "OVERLAY")
    tex:SetTexture(file)
    tex:SetSize(32 * 38 / 35, 32 * 43 / 36) -- 43x38 around a 36x35 icon, turned
    if side == "LEFT" then
        tex:SetTexCoord(r, t, l, t, r, bot, l, bot) -- bottom edge to the right
        tex:SetPoint("RIGHT", -inset, 0)
    else
        tex:SetTexCoord(l, bot, r, bot, l, t, r, t) -- bottom edge to the left
        tex:SetPoint("LEFT", inset, 0)
    end
    tex:Hide()
    return tex
end

-- side: the window's edge it hangs off, "LEFT" or "RIGHT". name is optional.
function ns.CreateBookmark(parent, side, onClick, name)
    local b = CreateFrame("Button", name, parent)
    b:SetSize(32, 32)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetTexture("Interface\\SpellBook\\SpellBook-SkillLineTab")
    b.bg:SetSize(64, 64)
    if side == "LEFT" then
        b.bg:SetTexCoord(1, 0, 0, 1) -- mirrored
        b.bg:SetPoint("TOPRIGHT", 3, 11)
    else
        b.bg:SetPoint("TOPLEFT", -3, 11)
    end
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    b.glow = {}
    for _, g in ipairs(GLOW_ATLASES) do b.glow[#b.glow + 1] = AddGlow(b, side, g[1], g[2]) end
    if #b.glow == 0 then
        local tex = b:CreateTexture(nil, "OVERLAY")
        tex:SetTexture("Interface\\Buttons\\CheckButtonHilight")
        tex:SetBlendMode("ADD")
        tex:SetAllPoints()
        tex:Hide()
        b.glow[1] = tex
    end
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b:SetScript("OnClick", onClick)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, side == "LEFT" and "ANCHOR_LEFT" or "ANCHOR_RIGHT")
        local c = self.labelColor or GOLD
        GameTooltip:SetText(self.label or "", c[1], c[2], c[3])
        if ns.BookmarkTooltip then ns.BookmarkTooltip(self, GameTooltip) end
        local hint = self.hint
        if type(hint) == "function" then hint = hint(self) end
        if hint then GameTooltip:AddLine(hint, 1, 1, 1, true) end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    function b:SetSelected(on)
        for _, tex in ipairs(self.glow) do tex:SetShown(on) end
    end
    return b
end
