--[[ Jdru Postmortem: Window.lua

The breakdown window: Summary, Abilities, Timeline and Log tabs, with arrows to
step through saved fights.
]]

local _, ns = ...

local WIDTH, HEIGHT = 500, 520
local CONTENT_W = WIDTH - 56
local TOP = -92 -- where a tab's filter bar starts

local win
local state = { tab = "Summary", role = nil, everyone = false, kind = nil, log = "all" }
local shown -- the recap on show

---------------------------------------------------------------------------
-- Shared bits
---------------------------------------------------------------------------
local function CodexHint(class)
    if class and ns.HasCodex() then
        GameTooltip:AddLine("Click for more info in ClassCodex (" .. ns.ClassName(class) .. ").", 0.5, 0.5, 0.5, true)
    end
    GameTooltip:AddLine("Shift-click to link it.", 0.5, 0.5, 0.5)
end

-- Tooltip and clicks for a row showing a known spell
local function SpellRow(r, id, enemyClass, extra)
    local role, class = ns.SpellRole(id)
    r.icon:SetTexture(ns.SpellIcon(id))
    r.onEnter = function()
        pcall(GameTooltip.SetSpellByID, GameTooltip, id)
        if GameTooltip:NumLines() == 0 then GameTooltip:SetText(ns.SpellName(id)) end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(ns.ROLE_NAME[role] .. (class and class ~= enemyClass and (" (" .. ns.ClassName(class) .. ")") or ""), 0.6, 0.8, 1)
        if extra then GameTooltip:AddLine(extra, 0.8, 0.8, 0.8, true) end
        CodexHint(class)
    end
    r.onClick = function()
        if IsModifiedClick and IsModifiedClick("CHATLINK") then ns.LinkSpell(id) else ns.OpenCodex(class) end
    end
    return role
end

local function Seconds(n) return string.format("%.1fs", n or 0) end

-- An enemy's heading. Click opens their class in ClassCodex.
local function EnemyHeader(y, e, recap)
    local r
    r, y = win.pool.Row(y)
    ns.SetClassIcon(r.icon, e.class)
    r.name:SetFontObject("GameFontNormal")
    r.name:SetWidth(CONTENT_W - 150)
    r.name:SetText(ns.EnemyName(e) .. "  |cff999999" .. ns.EnemyKind(e) .. "|r"
        .. (e.dead and (e.killedByYou and "  |cff50ff50killed|r" or "  |cff50ff50died|r") or ""))
    local grouped = #recap.enemies > 1 or IsInGroup()
    r.value:SetText(ns.Num(e.total) .. " to you")
    r.onEnter = function()
        GameTooltip:SetText(e.name or "?")
        GameTooltip:AddLine(ns.EnemyKind(e), 1, 1, 1)
        GameTooltip:AddLine(ns.Num(e.total) .. " damage to you", 1, 1, 1)
        if e.dealt then GameTooltip:AddLine(ns.Num(e.dealt) .. " damage to them" .. (grouped and ", from you and your group" or ""), 1, 1, 1) end
        if e.class and ns.HasCodex() then GameTooltip:AddLine("Click for more info in ClassCodex.", 0.5, 0.5, 0.5) end
    end
    r.onClick = function() ns.OpenCodex(e.class) end
    return y
end

---------------------------------------------------------------------------
-- Summary
---------------------------------------------------------------------------
local function DrawSummary(recap)
    local pool, y, r = win.pool, 0, nil
    _, y = pool.Text(y, "GameFontNormalLarge", ns.Headline(recap))

    local facts = { (recap.duration or 0) .. "s fight" }
    if (recap.ccCount or 0) > 0 or (recap.ccSeconds or 0) > 0 then
        facts[#facts + 1] = string.format("controlled %s (%d effects)", Seconds(recap.ccSeconds), recap.ccCount or 0)
    end
    local n = #(recap.interrupted or {})
    if n > 0 then facts[#facts + 1] = "interrupted " .. n .. (n == 1 and " time" or " times") end
    if (recap.interrupts or 0) > 0 then facts[#facts + 1] = "you interrupted " .. recap.interrupts end
    _, y = pool.Text(y, "GameFontHighlight", table.concat(facts, "  |cff666666/|r  "))
    y = y + 6

    for _, e in ipairs(recap.enemies) do
        y = EnemyHeader(y, e, recap)
        for i = 1, math.min(3, #e.spells) do
            local sp = e.spells[i]
            r, y = pool.Row(y)
            local role = SpellRow(r, sp.id, e.class)
            r.name:SetText(ns.SpellName(sp.id))
            r.tag:SetText(ns.ROLE_NAME[role])
            r.value:SetText(string.format("%s  (%d%%)", ns.Num(sp.amount), e.total > 0 and sp.amount / e.total * 100 + 0.5 or 0))
        end
        if e.gear then
            _, y = pool.Text(y, "GameFontNormalSmall", "Equipment")
            for _, link in ipairs(e.gear) do
                r, y = pool.Row(y)
                local icon = GetItemIcon and ns.Call(GetItemIcon, link) or ns.Call(C_Item and C_Item.GetItemIconByID, link)
                r.icon:SetTexture(icon or ns.UNKNOWN_ICON)
                r.name:SetWidth(CONTENT_W - 40)
                r.name:SetText(link)
                r.onEnter = function() pcall(GameTooltip.SetHyperlink, GameTooltip, link) end
                r.onClick = function()
                    if IsModifiedClick and IsModifiedClick("CHATLINK") and ChatEdit_InsertLink then ChatEdit_InsertLink(link) end
                end
            end
        end
        y = y + 8
    end

    if recap.deathHits then
        _, y = pool.Text(y, "GameFontNormal", "Your last moments")
        for i, h in ipairs(recap.deathHits) do
            r, y = pool.Row(y, true)
            if h.id then SpellRow(r, h.id) else r.icon:SetTexture(ns.UNKNOWN_ICON) end
            r.lead:SetText(string.format("-%.1fs", h.before or 0))
            r.name:SetText(h.id and ns.SpellName(h.id) or h.name or "?")
            r.tag:SetText(h.source or "")
            local hp = type(h.hp) == "number" and type(recap.maxHealth) == "number" and recap.maxHealth > 0
                and string.format("  |cff999999%d%% hp|r", h.hp / recap.maxHealth * 100) or ""
            r.value:SetText((i == #recap.deathHits and "|cffff5050" or "|cffffffff") .. ns.Num(h.amount) .. "|r" .. hp)
        end
        y = y + 8
    elseif recap.outcome == "died" then
        _, y = pool.Text(y, "GameFontDisableSmall", "The game's death recap had nothing for this death.")
    end

    if n > 0 then
        _, y = pool.Text(y, "GameFontNormal", "Interrupts on you")
        for _, s in ipairs(recap.interrupted) do
            local e = recap.enemies[s.enemy]
            r, y = pool.Row(y, true)
            if s.id then SpellRow(r, s.id) else r.icon:SetTexture(ns.UNKNOWN_ICON) end
            r.lead:SetText(Seconds(s.t))
            r.name:SetText("Your " .. (s.id and ns.SpellName(s.id) or "cast"))
            r.tag:SetText(e and ("by " .. e.name) or "")
        end
        y = y + 8
    end

    if recap.mySpells and #recap.mySpells > 0 then
        _, y = pool.Text(y, "GameFontNormal", "Your damage")
        for i = 1, math.min(8, #recap.mySpells) do
            local sp = recap.mySpells[i]
            r, y = pool.Row(y)
            SpellRow(r, sp.id)
            r.name:SetText(ns.SpellName(sp.id))
            r.tag:SetText(sp.target)
            r.value:SetText(ns.Num(sp.amount))
        end
        y = y + 8
    end

    if recap.unattributed then
        _, y = pool.Text(y, "GameFontDisableSmall", ns.Num(recap.unattributed) .. " damage came from attackers the game's meter didn't name.")
    end
    if recap.hidden then
        _, y = pool.Text(y, "GameFontDisableSmall", recap.hidden .. " spell(s) that hit you were hidden by the game.")
    end
    return y
end

---------------------------------------------------------------------------
-- Abilities
---------------------------------------------------------------------------
local function AbilitiesBar(recap)
    local present = {}
    for _, e in ipairs(recap.enemies) do
        for _, sp in ipairs(e.spells) do present[(ns.SpellRole(sp.id))] = true end
        for _, u in ipairs(ns.AlsoUsed(e)) do present[u.role] = true end
    end
    if state.role and not present[state.role] then state.role = nil end
    local items = { { "All", state.role == nil, function() state.role = nil; ns.RefreshWindow() end } }
    for _, role in ipairs(ns.ROLES) do
        if present[role.key] then
            items[#items + 1] = { role.name, state.role == role.key, function() state.role = role.key; ns.RefreshWindow() end }
        end
    end
    return items
end

local function DrawAbilities(recap)
    local pool, y, r = win.pool, 0, nil
    for _, e in ipairs(recap.enemies) do
        y = EnemyHeader(y, e, recap)
        local drawn = 0
        for _, sp in ipairs(e.spells) do
            if not state.role or (ns.SpellRole(sp.id)) == state.role then
                drawn = drawn + 1
                r, y = pool.Row(y)
                local extra = sp.deadly and "This landed the killing blow." or nil
                if sp.shared then extra = (extra and extra .. "\n" or "") .. "Others hit you with this too. Only this enemy's share is listed." end
                local role = SpellRow(r, sp.id, e.class, extra)
                r.name:SetText(ns.SpellName(sp.id))
                r.tag:SetText(e.pet and role == "item" and "Pet ability" or ns.ROLE_NAME[role])
                r.value:SetText(string.format("%s  (%d%%)%s", ns.Num(sp.amount), e.total > 0 and sp.amount / e.total * 100 + 0.5 or 0, sp.shared and "*" or ""))
            end
        end
        local also = {}
        for _, u in ipairs(ns.AlsoUsed(e)) do
            if not state.role or u.role == state.role then also[#also + 1] = u end
        end
        if #also > 0 then
            _, y = pool.Text(y, "GameFontNormalSmall", "Also used |cff999999(worked out: hover for why)|r")
            for _, u in ipairs(also) do
                r, y = pool.Row(y)
                SpellRow(r, u.id, e.class, u.why)
                r.name:SetText(ns.SpellName(u.id))
                r.tag:SetText(ns.ROLE_NAME[u.role])
            end
        end
        if drawn == 0 and #also == 0 then _, y = pool.Text(y, "GameFontDisableSmall", "Nothing seen. Try the Timeline or Log.") end

        -- what the class could have used, for the kinds the meter can't show
        if e.class and not e.pet and (not state.role or state.role == "defensive" or state.role == "bigcd" or state.role == "interrupt") then
            for _, role in ipairs(state.role and { state.role } or { "defensive", "bigcd", "interrupt" }) do
                local names = {}
                for _, a in ipairs(ns.ClassAbilities(e.class, role)) do names[#names + 1] = ns.SpellName(a.id) end
                if #names > 0 then
                    _, y = pool.Text(y, "GameFontDisableSmall", ns.ClassName(e.class) .. " has, not necessarily used ("
                        .. ns.ROLE_NAME[role]:lower() .. "): " .. table.concat(names, ", "))
                end
            end
        end
        y = y + 10
    end
    return y
end

---------------------------------------------------------------------------
-- Timeline: what they cast. Spells may be secret: drawn, never tested.
---------------------------------------------------------------------------
local function TimelineBar()
    local function kind(k) return function() state.kind = k; ns.RefreshWindow() end end
    return {
        { "All casts", state.kind == nil, kind(nil) },
        { "Helpful", state.kind == "helpful", kind("helpful") },
        { "Harmful", state.kind == "harmful", kind("harmful") },
        { state.everyone and "Everyone" or "This fight", false, function() state.everyone = not state.everyone; ns.RefreshWindow() end },
    }
end

-- Fades a row when its spell isn't of the chosen kind. The answer may be secret,
-- so the game does the fading.
local function FadeUnless(r, spell)
    if not state.kind or not C_Spell then return end
    local is = ns.Raw(state.kind == "helpful" and C_Spell.IsSpellHelpful or C_Spell.IsSpellHarmful, spell)
    if type(is) ~= "boolean" then return end
    local ok = r.SetAlphaFromBoolean and pcall(r.SetAlphaFromBoolean, r, is, 1, 0.12)
    if not ok and not ns.IsSecret(is) then r:SetAlpha(is and 1 or 0.12) end
    ns.Diag("hidden casts can be filtered", ok and "yes" or "no")
end

local function DrawTimeline(recap)
    local live, y, r = ns.live[recap], 0, nil
    if not live then
        _, y = win.pool.Text(y, "GameFontHighlight", "The timeline can't be saved: the game hides which spells these were. It's only there until you /reload or log out.")
        return y
    end
    local names, guids = {}, {}
    for _, e in ipairs(recap.enemies) do
        if e.name then names[e.name] = true end
        if e.guid then guids[e.guid] = true end
    end
    local list = {}
    for _, c in ipairs(live.casts) do
        if c.kind ~= "start" and (state.everyone or guids[c.guid] or (c.name and names[c.name])) then list[#list + 1] = c end
    end
    if state.kind ~= "helpful" then
        for _, c in ipairs(live.cc) do list[#list + 1] = { t = c.t, cc = c } end
    end
    for i, c in ipairs(list) do c.order = i end
    table.sort(list, function(a, b)
        if a.t ~= b.t then return a.t < b.t end
        return a.order < b.order
    end)
    if #list == 0 then
        _, y = win.pool.Text(y, "GameFontHighlight", "No enemy casts were seen. They only show while the enemy is your target or focus, or has a nameplate.")
        return y
    end

    local drew = true
    for _, c in ipairs(list) do
        r, y = win.secretPool.Row(y, true)
        r.lead:SetText(string.format("%s%.1fs", c.t < 0 and "" or "+", c.t))
        if c.cc then
            pcall(r.icon.SetTexture, r.icon, c.cc.icon)
            pcall(r.name.SetText, r.name, c.cc.text)
            r.tag:SetText("|cffff5050on you|r")
        else
            -- these two may return secrets: pass them straight on
            local icon = pcall(function() r.icon:SetTexture((C_Spell.GetSpellTexture(c.spell))) end)
            local name = pcall(function() r.name:SetText((C_Spell.GetSpellName(c.spell))) end)
            drew = drew and icon and name
            if not icon then r.icon:SetTexture(ns.UNKNOWN_ICON) end
            if not name then r.name:SetText("?") end
            r.tag:SetText("|c" .. ns.ClassHex(c.class) .. (c.name or "?") .. "|r")
            r.value:SetText(c.kind == "stopped" and "|cffff9900stopped|r" or "")
            FadeUnless(r, c.spell)
            -- only when the game didn't hide this one
            local id = ns.Plain(c.spell)
            if type(id) == "number" then SpellRow(r, id, c.class) end
        end
    end
    ns.Diag("cast icons and names drawn without errors", drew and "yes" or "no")
    _, y = win.pool.Text(y + 6, "GameFontDisableSmall",
        "Casts seen on your target, focus and nameplates. The game hides which spell each was, so they can be shown but not sorted by role. A spell can be both helpful and harmful.")
    return y
end

---------------------------------------------------------------------------
-- Log
---------------------------------------------------------------------------
local function ShowLines(lines)
    win.logFrame:Clear()
    for i = #lines, 1, -1 do -- newest first in the list
        local l = lines[i]
        pcall(win.logFrame.AddMessage, win.logFrame, l[1], l[2], l[3], l[4])
    end
    win.logNote:SetText(#lines == 0 and "No lines. The game may have dropped them, or this kind didn't happen." or "")
end

local function OpenLog(recap)
    local live, key = ns.live[recap], state.log
    win.logFrame:Clear()
    if live and live.log[key] then return ShowLines(live.log[key]) end
    if recap.sample then return win.logNote:SetText("No combat log for a test fight.") end
    if not live or recap ~= ns.db.recaps[1] or time() - recap.when > ns.LogRetention() then
        return win.logNote:SetText("The combat log is only there shortly after the latest fight, and can't be saved.")
    end
    win.logNote:SetText("Loading...")
    ns.LoadLog(recap, key, function(lines, problem)
        if lines then live.log[key] = lines end
        if not win:IsShown() or shown ~= recap or state.tab ~= "Log" or state.log ~= key then return end
        if lines then ShowLines(lines) else win.logNote:SetText(problem) end
    end)
end

local function LogBar(recap)
    local items = {}
    for _, f in ipairs(ns.LOG_FILTERS) do
        items[#items + 1] = { f.name, state.log == f.key, function()
            state.log = f.key
            ns.RefreshWindow()
            OpenLog(recap)
        end }
    end
    return items
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
local TABS = {
    { name = "Summary", draw = DrawSummary },
    { name = "Abilities", draw = DrawAbilities, bar = AbilitiesBar },
    { name = "Timeline", draw = DrawTimeline, bar = TimelineBar },
    { name = "Log", bar = LogBar },
}

local function IndexOf(recap)
    for i, r in ipairs(ns.db.recaps) do
        if r == recap then return i end
    end
end

local function Step(delta)
    local i = IndexOf(shown) or 1
    local r = ns.db.recaps[i + delta]
    if r then ns.ShowWindow(r) end
end

local function Build()
    local f = ns.CreatePanel("JdruPostmortemFrame", WIDTH, HEIGHT)
    f:SetPoint("CENTER", 0, 30)

    local function Arrow(kind, x, delta, tip)
        local b = CreateFrame("Button", nil, f)
        b:SetSize(24, 24)
        b:SetPoint("TOPRIGHT", x, -12)
        b:SetNormalTexture("Interface\\Buttons\\UI-SpellbookIcon-" .. kind .. "Page-Up")
        b:SetPushedTexture("Interface\\Buttons\\UI-SpellbookIcon-" .. kind .. "Page-Down")
        b:SetDisabledTexture("Interface\\Buttons\\UI-SpellbookIcon-" .. kind .. "Page-Disabled")
        b:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
        b:SetScript("OnClick", function() Step(delta) end)
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(tip)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        return b
    end
    f.older = Arrow("Prev", -64, 1, "Older fight")
    f.newer = Arrow("Next", -36, -1, "Newer fight")
    f.export = ns.CreateButton(f, "Export", 60, function() ns.ShowExport(shown, "json") end)
    f.export:SetPoint("TOPRIGHT", -94, -14)
    f.title:SetWidth(310)
    f.title:SetJustifyH("LEFT")
    f.title:SetWordWrap(false)

    f.tabs = {}
    for i, t in ipairs(TABS) do
        local b = ns.CreateButton(f, t.name, 100, function()
            state.tab = t.name
            ns.RefreshWindow()
            if t.name == "Log" then OpenLog(shown) end
        end)
        b:SetPoint("TOPLEFT", 16 + (i - 1) * 104, -60)
        f.tabs[i] = b
    end

    f.bar = ns.CreateBar(f, WIDTH - 32)
    f.bar:SetPoint("TOPLEFT", 16, TOP)

    f.scroll = CreateFrame("ScrollFrame", "JdruPostmortemScroll", f, "UIPanelScrollFrameTemplate")
    f.scroll:SetPoint("BOTTOMRIGHT", -36, 14)
    f.content = CreateFrame("Frame", nil, f.scroll)
    f.content:SetSize(CONTENT_W, 10)
    f.scroll:SetScrollChild(f.content)
    f.pool = ns.CreatePool(f.content, CONTENT_W)
    f.secretPool = ns.CreatePool(f.content, CONTENT_W)

    f.logFrame = CreateFrame("ScrollingMessageFrame", nil, f)
    f.logFrame:SetPoint("BOTTOMRIGHT", -18, 18)
    f.logFrame:SetFontObject(ChatFontSmall or GameFontHighlightSmall)
    f.logFrame:SetJustifyH("LEFT")
    f.logFrame:SetFading(false)
    f.logFrame:SetMaxLines(1000)
    f.logFrame:EnableMouseWheel(true)
    f.logFrame:SetScript("OnMouseWheel", function(self, delta)
        for _ = 1, IsShiftKeyDown() and 15 or 3 do
            if delta > 0 then self:ScrollUp() else self:ScrollDown() end
        end
    end)
    f.logNote = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.logNote:SetPoint("TOP", f.logFrame, "TOP", 0, -20)
    f.logNote:SetWidth(WIDTH - 80)
    return f
end

-- Redraws the window if it's open. With a recap: only if that one is on show.
function ns.RefreshWindow(only)
    if not (win and win:IsShown() and shown) or (only and only ~= shown) then return end
    local recap, i = shown, IndexOf(shown)
    local tab = TABS[1]
    for n, t in ipairs(TABS) do
        if t.name == state.tab then tab = t end
        if t.name == state.tab then win.tabs[n]:LockHighlight() else win.tabs[n]:UnlockHighlight() end
    end
    win.title:SetText(ns.TITLE)
    win.sub:SetText(string.format("%s%s%s", recap.zone and (recap.zone .. ", ") or "", date("%d %b %H:%M", recap.when),
        i and string.format("  (fight %d of %d)", i, #ns.db.recaps) or "  (test)"))
    win.older:SetEnabled(i ~= nil and i < #ns.db.recaps)
    win.newer:SetEnabled(i ~= nil and i > 1)

    win.pool.Reset()
    win.secretPool.Reset()
    local barH = win.bar.Set(tab.bar and tab.bar(recap) or {})
    local top = TOP - barH - 4
    win.scroll:SetShown(tab.draw ~= nil)
    win.logFrame:SetShown(tab.draw == nil)
    win.logNote:SetShown(tab.draw == nil)
    if tab.draw then
        win.scroll:SetPoint("TOPLEFT", 16, top)
        win.content:SetHeight(math.max(10, tab.draw(recap) + 6))
    else
        win.logFrame:SetPoint("TOPLEFT", 18, top)
    end
end

function ns.ShowWindow(recap)
    recap = recap or ns.db.recaps[1]
    if not recap then return ns.Print("no fights yet. One is saved after you fight an enemy player. /pm test shows a sample.") end
    win = win or Build()
    shown = recap
    if state.tab == "Log" then state.tab = "Summary" end
    win:Show()
    win:Raise()
    win.scroll:SetVerticalScroll(0)
    ns.RefreshWindow()
end

function ns.HideWindow()
    if win then win:Hide() end
    shown = nil
end

function ns.ToggleWindow()
    if win and win:IsShown() then win:Hide() else ns.ShowWindow() end
end
