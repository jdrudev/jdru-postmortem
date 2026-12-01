--[[ Jdru Postmortem: Window.lua

Two windows: the list of saved fights, and one fight. A fight has three sections that
fold: the enemies, the log of what they did in order, and the damage totals,
yours included. A tick box adds your attacks to the log, on the right.
]]

local _, ns = ...

local LIST_W, LIST_H = 470, 440
local FIGHT_H = 520
local WHO_W = 96 -- the enemy's name, when there are several
local SKULL = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull"

local list, win
local shown -- the fight on show
local focus -- the one enemy being shown, nil for all

---------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------
-- Tooltip and clicks for a row showing a known spell
local function SpellRow(r, id, extra)
    local role, class = ns.SpellRole(id)
    r.onEnter = function()
        pcall(GameTooltip.SetSpellByID, GameTooltip, id)
        if GameTooltip:NumLines() == 0 then GameTooltip:SetText(ns.SpellName(id)) end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(ns.ROLE_NAME[role], 0.6, 0.8, 1)
        if extra then GameTooltip:AddLine(extra, 0.8, 0.8, 0.8, true) end
        if class and ns.HasCodex() then
            GameTooltip:AddLine("Click for more info in ClassCodex (" .. ns.ClassName(class) .. ").", 0.5, 0.5, 0.5, true)
        end
        GameTooltip:AddLine("Shift-click to link it.", 0.5, 0.5, 0.5)
    end
    r.onClick = function()
        if IsModifiedClick and IsModifiedClick("CHATLINK") then ns.LinkSpell(id) else ns.OpenCodex(class) end
    end
end

-- Draws an event's icon and name. They may be secret, so they're passed straight on.
local function DrawSpell(r, c)
    local icon, name
    if c.hidden then -- from a saved fight: the spell couldn't be kept
        r.name:SetText("Hidden spell")
        name = true
    elseif c.aura then
        icon = pcall(function() r.icon:SetTexture(c.icon) end)
        name = pcall(function() r.name:SetText(c.text) end)
    else
        icon = pcall(function() r.icon:SetTexture((C_Spell.GetSpellTexture(c.spell))) end)
        name = pcall(function() r.name:SetText((C_Spell.GetSpellName(c.spell))) end)
    end
    if not icon then r.icon:SetTexture(ns.UNKNOWN_ICON) end
    if not name then r.name:SetText("?") end
    return c.hidden or (icon and name)
end

-- A school's name and icon, by its bit
local SCHOOLS = {
    { 1, "Physical", "Ability_MeleeDamage" }, { 2, "Holy", "Spell_Holy_HolyBolt" }, { 4, "Fire", "Spell_Fire_FlameBolt" },
    { 8, "Nature", "Spell_Nature_Lightning" }, { 16, "Frost", "Spell_Frost_FrostBolt02" },
    { 32, "Shadow", "Spell_Shadow_ShadowBolt" }, { 64, "Arcane", "Spell_Nature_StarFall" },
}

local function School(mask)
    for _, s in ipairs(SCHOOLS) do
        if mask == s[1] then return s[2] .. " hit", "Interface\\Icons\\" .. s[3] end
    end
    return "Hit", "Interface\\Icons\\Ability_MeleeDamage"
end

local TAG = { stopped = "|cffff9900stopped|r", channel = "|cff999999channel|r", buff = "|cff80ff80buff|r", debuff = "|cffff8080debuff|r" }

-- Events, in order. Two-sided: yours go on the right. many: say who did each.
local function DrawEvents(y, events, sided, many)
    local drew, r = true, nil
    for _, c in ipairs(events) do
        local left = not (sided and c.mine)
        r, y = win.secretPool.Row(y, not sided and "lead" or left and "left" or "right", many and left and WHO_W or nil)
        r.lead:SetText(c.phase or string.format("%.1fs", c.t))
        if c.kind == "death" then
            ns.TintRow(r, c.good and 0.2 or 1, c.good and 1 or 0.2, 0.2, 0.35)
        elseif c.who then
            local cr, cg, cb = ns.ClassColor(c.who.class)
            ns.TintRow(r, cr, cg, cb, 0.2)
        elseif c.mine then
            local cr, cg, cb = ns.ClassColor((select(2, UnitClass("player"))))
            ns.TintRow(r, cr, cg, cb, 0.2)
        else
            ns.TintRow(r, 0.5, 0.5, 0.5, 0.15)
        end
        if many and left and c.kind ~= "death" then
            r.who:SetText(c.who and ns.EnemyName(c.who) or "|cff808080" .. (c.source or "Unknown") .. "|r")
        end
        local id
        if c.kind == "death" then
            r.icon:SetTexture(SKULL)
            r.icon:SetTexCoord(0, 1, 0, 1)
            r.name:SetText((c.good and "|cff50ff50" or "|cffff5050") .. c.text .. "|r")
        elseif c.kind == "hit" then -- from the death recap: never secret
            id = c.spell
            r.icon:SetTexture(id and ns.SpellIcon(id) or ns.UNKNOWN_ICON)
            r.name:SetText(id and ns.SpellName(id) or c.text or "?")
            r.value:SetText("|cffff5050" .. ns.Num(c.amount) .. "|r")
        elseif c.kind == "struck" or c.kind == "heal" then -- the amount is secret, and isn't saved
            local text, icon = School(c.school)
            if c.kind == "heal" then text, icon = "Healed", "Interface\\Icons\\Spell_Holy_FlashHeal" end
            r.icon:SetTexture(icon)
            r.name:SetText(text .. (c.crit and " (crit)" or ""))
            if c.kind == "heal" then r.value:SetTextColor(0.3, 1, 0.3) else r.value:SetTextColor(1, 0.4, 0.4) end
            if c.live then drew = pcall(r.value.SetText, r.value, c.amount) and drew end
        else
            id = c.id or ns.Plain(c.spell)
            drew = DrawSpell(r, c) and drew
            local tag = type(id) == "number" and c.kind ~= "stopped" and c.kind ~= "debuff" and not c.mine and ns.BuffTag(id)
            r.value:SetText(tag and ("|cff80d0ff" .. tag .. "|r") or TAG[c.kind] or "")
        end
        if type(id) == "number" then SpellRow(r, id) end -- only when the game didn't hide it
    end
    if #events > 0 then ns.Diag("cast icons and names drawn without errors", drew and "yes" or "no") end
    return y
end

local function EnemyNote(sp)
    local note = sp.deadly and "This landed the killing blow." or nil
    if sp.shared then note = (note and note .. "\n" or "") .. "Others hit you with this too. Only this enemy's share is listed." end
    return note
end

-- One spell's damage, under its owner's bar
local function DamageRow(y, sp, note, class, top)
    local r
    r, y = win.pool.Row(y, "lead")
    r.icon:SetTexture(ns.SpellIcon(sp.id))
    r.name:SetText(ns.SpellName(sp.id))
    r.value:SetText(ns.Num(sp.amount) .. (sp.shared and "*" or ""))
    local cr, cg, cb = ns.ClassColor(class)
    ns.BarRow(r, cr, cg, cb, top > 0 and sp.amount / top or 0, 0.35)
    SpellRow(r, sp.id, note)
    return y
end

-- A small heading on one side
local function SideLabel(y, layout, text)
    local r
    r, y = win.pool.Row(y, layout)
    r.icon:Hide()
    r.hl:Hide()
    r.name:SetFontObject("GameFontNormalSmall")
    r.name:SetWidth(r.name:GetWidth() + 60)
    r.name:SetText(text)
    return y
end

---------------------------------------------------------------------------
-- The attack log
---------------------------------------------------------------------------
local function Players(recap)
    local n = 0
    for _, e in ipairs(recap.enemies) do
        if not e.pet then n = n + 1 end
    end
    return n
end

local function IsFrom(c, e)
    if e.pet then return false end
    if e.guid and c.guid then return e.guid == c.guid end
    return c.name ~= nil and ns.ShortName(c.name) == ns.ShortName(e.name)
end

-- Everything in the fight, in order. Each event gets who: the enemy it's from,
-- nil if the game didn't say, and mine for yours. With focus, only that enemy's.
local function Timeline(recap, withMine)
    local live, out, theirs = ns.live[recap], {}, 0
    local alone = Players(recap) == 1
    local function add(c, who, source)
        local copy = {}
        for k, v in pairs(c) do copy[k] = v end
        copy.who, copy.source, copy.order = who, source, #out + 1
        out[#out + 1] = copy
        if not c.mine and c.kind ~= "death" then theirs = theirs + 1 end
        return copy
    end
    local diedAt = recap.diedAt or recap.duration or 0
    local firstHit
    for _, h in ipairs(recap.deathHits or {}) do
        local t = diedAt - (h.before or 0)
        if not firstHit or t < firstHit then firstHit = t end
    end
    local timed = {} -- "spellID:name" of the enemy buffs with a time
    for _, c in ipairs(live and live.casts or recap.casts or {}) do
        local who
        for _, e in ipairs(recap.enemies) do
            if IsFrom(c, e) then who = e break end
        end
        local id = c.id or ns.Plain(c.spell)
        if who and c.kind == "buff" and id then timed[id .. ":" .. who.name] = true end
        local unknown = (c.kind == "debuff" or c.kind == "struck") and not c.guid
        if unknown and alone then who = ns.MainEnemy(recap) end
        -- the death recap has the same hits, with their spells
        local again = c.kind == "struck" and firstHit and c.t >= firstHit - 0.3
        -- casts by players who weren't in this fight are left out
        if not again and (who or unknown) and (not focus or who == focus) then add(c, who).live = live ~= nil end
    end
    for _, h in ipairs(recap.deathHits or {}) do
        local t, who = diedAt - (h.before or 0), nil
        for _, e in ipairs(recap.enemies) do
            if e.name == h.source then who = e break end
        end
        if t > -6 and (not focus or who == focus) then
            add({ t = t, kind = "hit", spell = h.id, text = h.name, amount = h.amount }, who, h.source)
        end
    end
    -- buffs read before and after the fight
    for _, e in ipairs(recap.enemies) do
        for id, phase in pairs(not (focus and e ~= focus) and e.auras or {}) do
            local _, ability = ns.FindAbility(id)
            if (ns.BuffTag(id) or not ability) and not timed[id .. ":" .. e.name] then
                local start = phase == "start"
                add({ t = start and 0 or recap.duration or 0, seq = start and -1 or 1e8, kind = "buff", spell = id,
                    phase = start and "start" or "end" }, e)
            end
        end
    end
    for _, e in ipairs(recap.enemies) do
        if e.diedAt and (not focus or e == focus) then
            add({ t = e.diedAt, seq = 1e9, kind = "death", text = e.name .. " died", good = true }, e)
        end
    end
    if recap.outcome == "died" then
        add({ t = diedAt, seq = 1e9, kind = "death", text = "You died" }).mine = withMine
    end
    if withMine then
        for _, c in ipairs(live and live.myCasts or recap.myCasts or {}) do
            c = { t = c.t, seq = c.seq, spell = c.spell, mine = true }
            add(c)
        end
    end
    table.sort(out, function(a, b)
        if a.t ~= b.t then return a.t < b.t end
        if (a.seq or 0) ~= (b.seq or 0) then return (a.seq or 0) < (b.seq or 0) end
        return a.order < b.order
    end)
    return out, theirs
end

-- The enemies, with the damage each way. Click one to show only them.
local function DrawEnemies(y, recap, many)
    for _, e in ipairs(recap.enemies) do
        local r
        r, y = win.pool.Row(y)
        ns.SetClassIcon(r.icon, e.class)
        r.icon:SetSize(28, 28)
        local cr, cg, cb = ns.ClassColor(e.class)
        ns.TintRow(r, cr, cg, cb, 0.28)
        local end_ = recap.outcome == "died" and recap.killer == e.name and "  |cffff5050killed you|r"
            or e.dead and (e.killedByYou and "  |cff50ff50killed|r" or "  |cff50ff50died|r") or ""
        r:SetHeight(36)
        y = y + 16 -- 36 tall, with a gap
        r.name:SetFontObject("GameFontNormal")
        r.name:ClearAllPoints()
        r.name:SetPoint("TOPLEFT", 42, 0)
        r.name:SetText(ns.EnemyName(e) .. end_)
        r.sub:ClearAllPoints()
        r.sub:SetPoint("TOPLEFT", 42, -15)
        r.sub:SetWidth(win.contentWidth - 46)
        r.sub:SetText(ns.EnemyKind(e))
        local room = win.contentWidth >= 440 -- for the damage; it is in Totals too
        r.name:SetWidth(win.contentWidth - 46 - (room and 190 or 0))
        r.value:SetWidth(180)
        r.value:SetText(room and (ns.Num(e.total) .. " to you" .. (e.pet and "" or "  |cff666666/|r  " .. ns.Num(ns.DamageTo(recap, e)) .. " from you")) or "")
        if many then
            r:SetAlpha((not focus or focus == e) and 1 or 0.4)
            r.onEnter = function()
                GameTooltip:SetText(ns.EnemyName(e))
                GameTooltip:AddLine(ns.EnemyKind(e), 1, 1, 1)
                GameTooltip:AddLine(focus == e and "Click to show everyone." or "Click to show only them.", 0.5, 0.5, 0.5)
            end
            r.onClick = function()
                if focus == e then focus = nil else focus = e end
                win.ScrollToTop()
                ns.RefreshWindow()
            end
        else
            r.hl:Hide()
        end
    end
    return y + 6
end

local function DrawTimeline(y, recap, sided, many)
    local events, theirs = Timeline(recap, sided)
    local _
    if sided then
        SideLabel(y, "left", "Theirs")
        y = SideLabel(y, "right", "Yours")
    end
    if theirs == 0 then _, y = win.pool.Text(y, "GameFontDisableSmall", "No times for this fight. Totals shows what hit you.") end
    local from = y
    y = DrawEvents(y, events, sided, many)
    -- a thin copper line either side of the times
    local a, b = win.pool.Middle()
    for i, x in ipairs({ a + 1, b - 2 }) do
        local line = win.spine[i]
        line:ClearAllPoints()
        line:SetPoint("TOPLEFT", x, -from)
        line:SetHeight(math.max(1, y - from))
        line:SetShown(sided and y > from)
    end
    return y + 6
end

local MY_NOTE = "Your spells cover everyone you hit, not only these enemies."

-- A damage meter: you and each enemy, most first, with their spells
local function DrawTotals(y, recap)
    local list, mine = {}, 0
    for _, e in ipairs(recap.enemies) do
        if not focus or e == focus then
            mine = mine + ns.DamageTo(recap, e)
            list[#list + 1] = { e = e, class = e.class, name = ns.EnemyName(e), total = e.total, spells = e.spells, fold = "theirSpells" }
        end
    end
    local spells = {}
    for _, sp in ipairs(recap.mySpells or {}) do
        -- an earlier version saved ID 0: a total with no spell
        if sp.id ~= 0 then spells[#spells + 1] = sp end
    end
    local _, class = UnitClass("player")
    local covers = #spells > 0 and (recap.mySpellsAll or focus) and true or false
    list[#list + 1] = { class = class, name = "|c" .. ns.ClassHex(class) .. "You|r", total = mine, spells = spells, fold = "mySpells", covers = covers }
    for i, x in ipairs(list) do x.order = i end
    table.sort(list, function(a, b)
        if a.total ~= b.total then return a.total > b.total end
        return a.order < b.order
    end)
    local top, seconds = list[1].total, math.max(1, recap.duration or 1)
    for i, x in ipairs(list) do
        local r
        r, y = win.pool.Row(y + 2)
        ns.SetClassIcon(r.icon, x.class)
        local cr, cg, cb = ns.ClassColor(x.class)
        ns.BarRow(r, cr, cg, cb, top > 0 and x.total / top or 0, 0.7)
        local folded = ns.db.folded[x.fold] and #x.spells > 0
        r.name:SetFontObject("GameFontNormal")
        r.name:SetWidth(win.contentWidth - 170)
        r.name:SetText("|cffffffff" .. i .. "|r  " .. x.name .. (folded and "  |cff999999+" .. #x.spells .. "|r" or ""))
        r.value:SetWidth(130)
        r.value:SetText(ns.Num(x.total) .. "  |cffcccccc(" .. ns.Num(x.total / seconds) .. "/s)|r")
        r.onEnter = function()
            GameTooltip:SetText(x.name)
            GameTooltip:AddLine(x.e and "Damage to you" or "Your damage to them", 1, 1, 1)
            if x.covers then GameTooltip:AddLine(MY_NOTE, 0.8, 0.8, 0.8, true) end
            if #x.spells > 0 then GameTooltip:AddLine(folded and "Click to show the spells." or "Click to hide the spells.", 0.5, 0.5, 0.5) end
        end
        r.onClick = function()
            ns.db.folded[x.fold] = not ns.db.folded[x.fold] or nil
            ns.RefreshWindow()
        end
        if not folded then
            for _, sp in ipairs(x.spells) do
                y = DamageRow(y, sp, x.e and EnemyNote(sp) or x.covers and MY_NOTE or nil, x.class, top)
            end
        end
    end
    return y + 6
end

---------------------------------------------------------------------------
-- The windows
---------------------------------------------------------------------------
local function When(recap) return date("%d %b %H:%M", recap.when) end

-- Wider for both sides and for several enemies. The left edge stays put.
local function SetLayout(sided, many)
    local w = sided and (many and 680 or 600) or (many and 500 or 400)
    local content = w - 50
    win.pool.SetWidth(content, many and 350 or nil)
    win.secretPool.SetWidth(content, many and 350 or nil)
    if win.width == w then return end
    win.width = w
    win.head:SetWidth(w - 180)
    win.sub:SetWidth(w - 180)
    local left, top = win:GetLeft(), win:GetTop()
    if left and top then
        win:ClearAllPoints()
        win:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
    end
    win:SetWidth(w)
    win.SetContentWidth(content)
end

local function BuildFight()
    local f = ns.CreatePanel("JdruPostmortemFrame", 400, FIGHT_H)
    f.width = 400
    f:SetPoint("TOPLEFT", UIParent, "CENTER", 30, 290)
    f.head:SetWidth(220)
    f.sub:SetWidth(220)
    local check = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
    check:SetSize(24, 24)
    check:SetPoint("TOPRIGHT", -100, -32)
    check:SetHitRectInsets(0, -78, 0, 0)
    local label = check:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetPoint("LEFT", check, "RIGHT", 2, 0)
    label:SetText("Your attacks")
    check:SetScript("OnClick", function(self)
        ns.db.showMine = self:GetChecked() and true or false
        f.ScrollToTop()
        ns.RefreshWindow()
    end)
    f.check = check
    ns.AddScroll(f, FIGHT_H)
    f.pool = ns.CreatePool(f.content, f.contentWidth)
    f.secretPool = ns.CreatePool(f.content, f.contentWidth)
    f.sections, f.cards, f.spine = {}, {}, {}
    for i = 1, 2 do
        f.spine[i] = f.content:CreateTexture(nil, "ARTWORK")
        f.spine[i]:SetWidth(1.5)
        local c = ns.THEME.copper
        f.spine[i]:SetColorTexture(c[1], c[2], c[3], 0.45)
    end
    return f
end

local function BuildList()
    local f = ns.CreatePanel("JdruPostmortemList", LIST_W, LIST_H)
    f:SetPoint("CENTER", -210, 30)
    f.portrait:SetTexture(ns.ADDON_ICON)
    f.portrait:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    f.head:SetText("Your fights")
    ns.AddScroll(f, LIST_H)
    f.pool = ns.CreatePool(f.content, f.contentWidth)
    return f
end

-- "You died", "2 kills"
local function Outcome(recap)
    local kills, deaths = 0, 0
    for _, e in ipairs(recap.enemies) do
        if e.dead then deaths = deaths + 1 end
        if e.dead and e.killedByYou then kills = kills + 1 end
    end
    if recap.outcome == "died" then
        return "|cffff5050You died|r" .. (kills > 0 and ("|cff50ff50, " .. kills .. (kills == 1 and " kill|r" or " kills|r")) or "")
    end
    if kills > 1 then return "|cff50ff50" .. kills .. " kills|r" end
    if kills == 1 then return "|cff50ff50Killed|r" end
    return deaths > 0 and "|cff50ff50Enemy died|r" or "|cffffffffFought|r"
end

local function Names(recap)
    local out, petsOnly = {}, Players(recap) == 0
    for _, e in ipairs(recap.enemies) do
        if petsOnly or not e.pet then out[#out + 1] = ns.ClassIconText(e.class) .. ns.EnemyName(e) end
    end
    return table.concat(out, "   ")
end

local function RefreshList()
    if not (list and list:IsShown()) then return end
    local y, r, _ = 0, nil, nil
    list.pool.Reset()
    list.sub:SetText(#ns.db.recaps > 0 and (#ns.db.recaps .. " saved") or "")
    local function add(recap)
        r, y = list.pool.Row(y)
        r.icon:Hide()
        r.lead:ClearAllPoints()
        r.lead:SetPoint("LEFT", 8, 0)
        r.lead:SetWidth(90)
        r.lead:SetJustifyH("LEFT")
        r.lead:SetText(Outcome(recap))
        r.value:SetText("|cff999999" .. When(recap) .. "|r")
        r.name:ClearAllPoints()
        r.name:SetPoint("TOPLEFT", 100, -6)
        r.name:SetSize(list.contentWidth - 100 - 96, 0)
        r.name:SetWordWrap(true)
        r.name:SetText(Names(recap))
        local h = math.max(24, math.ceil(r.name:GetStringHeight() or 0) + 10)
        r:SetHeight(h)
        y = y - 22 + h + 2
        if recap.outcome == "died" then
            ns.TintRow(r, 1, 0.25, 0.25, 0.22)
        elseif recap.outcome == "killed" then
            ns.TintRow(r, 0.25, 1, 0.25, 0.16)
        else
            ns.TintRow(r, 0.6, 0.6, 0.6, 0.12)
        end
        r.onClick = function() ns.ShowWindow(recap) end
    end
    if ns.sample then add(ns.sample) end
    for _, recap in ipairs(ns.db.recaps) do add(recap) end
    if #ns.db.recaps == 0 then
        _, y = list.pool.Text(y, "GameFontHighlight", "No fights yet. One is saved after you fight an enemy player.")
    end
    list.SetContentHeight(y + 6)
end

-- A section's title. Returns the y below it, and whether the section is open.
local function Section(y, key, text)
    local b = win.sections[key]
    if not b then
        b = ns.CreateSection(win.content, function()
            ns.db.folded[key] = not ns.db.folded[key] or nil
            ns.RefreshWindow()
        end)
        win.sections[key] = b
    end
    local folded = ns.db.folded[key]
    return b.Draw(y, win.contentWidth, text, folded), not folded
end

-- A dark inset behind a section's rows
local function Card(key, from, to)
    local t = win.cards[key]
    if not t then
        t = win.content:CreateTexture(nil, "BACKGROUND")
        t:SetColorTexture(0, 0, 0, 0.3)
        win.cards[key] = t
    end
    t:ClearAllPoints()
    t:SetPoint("TOPLEFT", 0, -from)
    t:SetSize(win.contentWidth, math.max(1, to - from))
    t:SetShown(to > from)
end

-- Redraws what's open. With a recap: the fight window only if it shows that one.
function ns.RefreshWindow(only)
    RefreshList()
    if not (win and win:IsShown() and shown) or (only and only ~= shown) then return end
    local recap, sided, y, _ = shown, ns.db.showMine, 0, nil
    local many = #recap.enemies > 1
    local class = ns.MainEnemy(recap).class
    ns.SetClassIcon(win.portrait, class)
    win.Glow(ns.ClassColor(class))
    win.head:SetText(ns.Headline(recap))
    win.sub:SetText((recap.zone and (recap.zone .. ", ") or "") .. When(recap))
    win.check:SetChecked(sided)
    win.pool.Reset()
    win.secretPool.Reset()
    SetLayout(sided, many)
    local open
    local title = many and "Enemies" or "Enemy"
    if focus and ns.db.folded.enemies then title = title .. ": only " .. ns.EnemyName(focus) end
    y, open = Section(y, "enemies", title)
    local from = y
    if open then y = DrawEnemies(y, recap, many) end
    Card("enemies", from - 2, open and y - 4 or 0)
    y, open = Section(y, "log", "Log")
    for _, line in ipairs(win.spine) do line:Hide() end
    if open then y = DrawTimeline(y, recap, sided, many) end
    y, open = Section(y, "totals", "Totals")
    from = y
    if open then y = DrawTotals(y, recap) end
    Card("totals", from - 2, open and y - 2 or 0)
    if open then
        if recap.unattributed then
            _, y = win.pool.Text(y, "GameFontDisableSmall", ns.Num(recap.unattributed) .. " damage came from attackers the game's meter didn't name.")
        end
        if recap.hidden then
            _, y = win.pool.Text(y, "GameFontDisableSmall", recap.hidden .. " spell(s) were hidden by the game.")
        end
    end
    win.SetContentHeight(y + 6)
end

function ns.ShowWindow(recap)
    win = win or BuildFight()
    if shown ~= recap then focus = nil end
    shown = recap
    win:Show()
    win:Raise()
    win.ScrollToTop()
    ns.RefreshWindow()
end

function ns.ToggleList()
    if list and list:IsShown() then return list:Hide() end
    list = list or BuildList()
    list:Show()
    list:Raise()
    RefreshList()
end

-- The fight on show, or nil
function ns.ShownFight()
    return win and win:IsShown() and shown or nil
end

-- After the saved fights are removed
function ns.ClearWindows()
    if win then win:Hide() end
    shown, focus, ns.sample = nil, nil, nil
    RefreshList()
end
