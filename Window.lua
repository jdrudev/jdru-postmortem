--[[ Jdru Postmortem: Window.lua

Two windows: the list of saved fights, with stats over all of them, and one fight. A
fight has you and the enemies at the top, with the damage each way, and the log of what
they did in order. A tick box adds your attacks to the log, on the right.
]]

local _, ns = ...

local LIST_W, LIST_H = 470, 440
local FIGHT_H = 520
local WHO_W = 72 -- the enemy's first name, when there are several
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
        ns.Try(GameTooltip.SetSpellByID, GameTooltip, id)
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
        icon = ns.Try(function() r.icon:SetTexture(c.icon) end)
        name = ns.Try(function() r.name:SetText(c.text) end)
    else
        icon = ns.Try(function() r.icon:SetTexture((C_Spell.GetSpellTexture(c.spell))) end)
        name = ns.Try(function() r.name:SetText((C_Spell.GetSpellName(c.spell))) end)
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

-- What an enemy being immune most likely means, by class: a short guess, and why
local IMMUNE_HINT = {
    PALADIN = { "bubble?", "On a paladin, most likely Divine Shield." },
    MAGE = { "Ice Block?", "On a mage, most likely Ice Block." },
}
-- What a hit on you of a school most likely was, by the enemy's class: a short guess,
-- why, and an icon. The game never names the spell.
local HIT_HINT = {
    ROGUE = { [8] = { "Poison", "Nature damage from a rogue is most likely a poison.", "Ability_Poisons" } },
    PALADIN = { [2] = { "Seal", "Holy damage from a paladin is most likely a seal or Judgement.", "Ability_ThunderBolt" } },
}

-- When a row happened, or the span of a grouped one
local function Span(c)
    if c.count then return string.format("%d times, %.1fs to %.1fs", c.count, c.t, c.last) end
    return string.format("At %.1fs", c.t)
end

-- A hit that landed but was partly stopped: its label, and the tooltip's word
local PARTIAL = { BLOCK = { "Blocked hit", "blocked" }, ABSORB = { "Absorbed hit", "absorbed" }, RESIST = { "Resisted hit", "resisted" } }

-- A hit on you, or several in a row: "Hit you", "Crit you x3", "Blocked hit", "Poison crit? x2"
local function DrawStruck(r, c)
    local school, icon = School(c.school)
    local hint = c.who and HIT_HINT[c.who.class] and HIT_HINT[c.who.class][c.school]
    local partial = PARTIAL[c.partial]
    local label = hint and hint[1] .. (c.crit and " crit" or "") .. "?"
        or partial and partial[1] or c.crit and "Crit you" or "Hit you"
    r.icon:SetTexture(hint and "Interface\\Icons\\" .. hint[3] or icon)
    r.name:SetText(label .. (c.count and " x" .. c.count or ""))
    r.onEnter = function()
        GameTooltip:SetText(school .. (c.crit and " (critical)" or ""))
        GameTooltip:AddLine(Span(c), 1, 1, 1)
        if partial then GameTooltip:AddLine("It landed, but part of it was " .. partial[2] .. ".", 1, 1, 1, true) end
        if hint then GameTooltip:AddLine(hint[2], 0.5, 0.8, 1, true) end
        GameTooltip:AddLine("The game doesn't say which spell. Press + on an enemy for the spells that hit you.", 0.8, 0.8, 0.8, true)
    end
end

-- A hit on an enemy, or several in a row: "Hit them", "Crit Lassim x2". Yours when
-- you're alone. named: as DrawAvoided.
local function DrawHitThem(r, c, named)
    local school, icon = School(c.school)
    local name = ns.ShortName(c.who and c.who.name or c.name) or "them"
    r.icon:SetTexture(icon)
    r.name:SetText((c.crit and "Crit " or "Hit ") .. (named and name or "them") .. (c.count and " x" .. c.count or ""))
    r.onEnter = function()
        GameTooltip:SetText(school .. " on " .. name .. (c.crit and " (critical)" or ""))
        GameTooltip:AddLine(Span(c), 1, 1, 1)
        GameTooltip:AddLine("The game doesn't say whose hit it was: in a group it may be a friend's.", 0.8, 0.8, 0.8, true)
    end
end

-- An attack that didn't land, or several in a row. Theirs on you: "You dodged x2".
-- Yours on them: "Lassim immune x4", or "They were immune" when named is false (one
-- enemy, or their name is in the who column already).
local function DrawAvoided(r, c, named)
    local a = ns.AVOIDED[c.action] or { named = "%s: " .. tostring(c.action), they = tostring(c.action), you = tostring(c.action), icon = "Ability_MeleeDamage" }
    local name = ns.ShortName(c.who and c.who.name or c.name) or "them"
    local label = c.you and a.you or named and string.format(a.named, name) or a.they
    local hint = not c.you and c.action == "IMMUNE" and c.who and IMMUNE_HINT[c.who.class]
    r.icon:SetTexture("Interface\\Icons\\" .. a.icon)
    r.name:SetText(label .. (c.count and " x" .. c.count or ""))
    -- the guess wins the value column; then the span is only in the tooltip
    if hint then
        r.value:SetText("|cff80d0ff" .. hint[1] .. "|r")
    elseif c.count and c.last > c.t then
        r.value:SetText(string.format("|cff999999to %.1fs|r", c.last))
    end
    r.onEnter = function()
        GameTooltip:SetText(c.you and a.you or string.format(a.named, name))
        GameTooltip:AddLine(Span(c), 1, 1, 1)
        if hint then GameTooltip:AddLine(hint[2], 0.5, 0.8, 1, true) end
        GameTooltip:AddLine(c.you and c.bySpell and "An enemy's spell on you that didn't land. The game doesn't say whose."
            or c.you and "An enemy's attack on you that didn't land. The game doesn't say whose."
            or "An attack on them that didn't land. The game doesn't say whose: in a group it may be a friend's.", 0.8, 0.8, 0.8, true)
    end
end

-- An enemy's first name in class colour, or the full one if another shares it
local function LogName(e)
    local short = not e.pet and ns.ShortName(e.name)
    if not short then return ns.EnemyName(e) end
    for _, other in ipairs(shown.enemies) do
        if other ~= e and ns.ShortName(other.name) == short then return ns.EnemyName(e) end
    end
    return "|c" .. ns.ClassHex(e.class) .. short .. "|r"
end

-- Each type of crowd control the game names: what to call it, and an icon for it
local CC_TYPES = {
    STUN = { "Stunned", "Ability_Rogue_KidneyShot" }, STUN_MECHANIC = { "Stunned", "Ability_Rogue_KidneyShot" },
    ROOT = { "Rooted", "Spell_Frost_FrostNova" }, FEAR = { "Feared", "Spell_Shadow_Possession" },
    FEAR_MECHANIC = { "Feared", "Spell_Shadow_Possession" }, SILENCE = { "Silenced", "Spell_Shadow_ImpPhaseShift" },
    CONFUSE = { "Disoriented", "Spell_Nature_Polymorph" }, CHARM = { "Charmed", "Spell_Shadow_ShadowWordDominate" },
    POSSESS = { "Charmed", "Spell_Shadow_ShadowWordDominate" }, DISARM = { "Disarmed", "Ability_Warrior_Disarm" },
    PACIFY = { "Pacified", "Spell_Holy_Silence" }, PACIFYSILENCE = { "Pacified", "Spell_Holy_Silence" },
    SCHOOL_INTERRUPT = { "Locked out", "Ability_Kick" },
}

-- Crowd control landing on you. Its icon and text may be secret.
local function DrawControl(r, c)
    local orange = CreateColor(1, 0.6, 0, 0.35)
    ns.TintRow(r, 1, 0.6, 0, 0.5)
    ns.Try(r.glow.SetGradient, r.glow, "HORIZONTAL", orange, orange) -- across the whole row
    r.value:SetText(c.dur and string.format("|cffff9900%.1fs|r", c.dur) or "")
    local kind = CC_TYPES[c.type]
    local label = c.spell and ns.SpellName(c.spell) or kind and kind[1] or c.type and "Crowd control"
    local drawn = c.live and c.drawable and DrawSpell(r, { aura = true, icon = c.icon, text = c.text })
    if c.spell then
        r.icon:SetTexture(ns.SpellIcon(c.spell))
    elseif not drawn then
        r.icon:SetTexture(kind and "Interface\\Icons\\" .. kind[2] or ns.UNKNOWN_ICON) -- not a sheep: it may not be one
    end
    if label or not drawn then r.name:SetText("|cffff9900" .. (label or "Effect") .. "|r") end
end

-- Events, in order. Two-sided: each goes on the side of whoever acted, so yours
-- (your casts, and your attacks they dodged) go on the right. many: say who did each.
local function DrawEvents(y, events, sided, many)
    local drew, r = true, nil
    for _, c in ipairs(events) do
        local left = not (sided and (c.mine or c.yours))
        r, y = win.secretPool.Row(y, not sided and "lead" or left and "left" or "right", many and left and WHO_W or nil)
        local time = c.phase or string.format("%.1fs", c.t)
        r.lead:SetText(c.held and "|cffff9900" .. time .. "|r" or time)
        if c.held then ns.MarkHeld(r, sided) end
        if c.kind == "death" then
            ns.TintRow(r, c.good and 0.2 or 1, c.good and 1 or 0.2, 0.2, 0.35)
        elseif c.mine or c.yours then
            local cr, cg, cb = ns.ClassColor((select(2, UnitClass("player"))))
            ns.TintRow(r, cr, cg, cb, 0.2)
        elseif c.who then
            local cr, cg, cb = ns.ClassColor(c.who.class)
            ns.TintRow(r, cr, cg, cb, 0.2)
        else
            ns.TintRow(r, 0.5, 0.5, 0.5, 0.15)
        end
        if many and left and c.kind ~= "death" and c.kind ~= "free" then
            r.who:SetText(c.who and LogName(c.who) or "|cff808080" .. (c.source or "?") .. "|r")
        end
        local id
        if c.kind == "death" then
            r.icon:SetTexture(SKULL)
            r.icon:SetTexCoord(0, 1, 0, 1)
            r.name:SetText((c.good and "|cff50ff50" or "|cffff5050") .. c.text .. "|r")
        elseif c.kind == "cc" then -- on you
            id = c.spell
            DrawControl(r, c)
        elseif c.kind == "free" then
            r.icon:Hide()
            r.name:SetText("|cffff9900Free|r")
        elseif c.kind == "hit" then -- from the death recap: never secret
            id = c.spell
            r.icon:SetTexture(id and ns.SpellIcon(id) or ns.UNKNOWN_ICON)
            r.name:SetText((id and ns.SpellName(id) or c.text or "?") .. (c.pet and " |cff999999(" .. c.pet .. ")|r" or ""))
            local over = type(c.overkill) == "number" and c.overkill > 0 and c.overkill
            if over then
                r.value:SetWidth(104)
                r.name:SetWidth(math.max(1, r.nameW - 40))
            end
            r.value:SetText("|cffff5050" .. ns.Num(c.amount) .. "|r" .. (over and " |cff999999(" .. ns.Num(over) .. " overkill)|r" or ""))
        elseif c.kind == "struck" or c.kind == "heal" or c.kind == "hitThem" then -- the amount is secret, and isn't saved
            if c.kind == "heal" then
                r.icon:SetTexture("Interface\\Icons\\Spell_Holy_FlashHeal")
                r.name:SetText("Healed" .. (c.count and " x" .. c.count or ""))
                r.value:SetTextColor(0.3, 1, 0.3)
            elseif c.kind == "hitThem" then
                DrawHitThem(r, c, many and not left)
                r.value:SetTextColor(1, 0.82, 0)
            else
                DrawStruck(r, c)
                r.value:SetTextColor(1, 0.4, 0.4)
            end
            if c.count and c.last > c.t then r.value:SetText(string.format("|cff999999to %.1fs|r", c.last)) end
            if c.live then drew = ns.Try(r.value.SetText, r.value, c.amount) and drew end
        elseif c.kind == "avoid" then
            DrawAvoided(r, c, many and not left) -- the who column names them on the left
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

-- " (Rank 2)", if another of these spells has the same name
local function RankText(sp, spells)
    local name, again = ns.SpellName(sp.id), false
    for _, other in ipairs(spells) do
        if other.id ~= sp.id and ns.SpellName(other.id) == name then again = true end
    end
    local _, s = ns.FindAbility(sp.id)
    if not (again and s) then return "" end
    for i = 1, #s[1], 2 do
        if s[1][i] == sp.id then return " |cff999999(Rank " .. (i + 1) / 2 .. ")|r" end
    end
    return ""
end

-- One spell's damage, under its owner's bar
local function DamageRow(y, sp, spells, note, class, top)
    local r
    r, y = win.pool.Row(y, "lead")
    r.icon:SetTexture(ns.SpellIcon(sp.id))
    r.name:SetText(ns.SpellName(sp.id) .. RankText(sp, spells))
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
    r.name:ClearAllPoints()
    r.name:SetPoint(r.side, r.side == "LEFT" and 6 or -6, 0)
    r.name:SetWidth(r.nameW + 60)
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

-- The death recap names pets, but the meter counts their hits as their owner's.
-- The one enemy whose pet this can be, or nil: a pet class, with enough damage from
-- every spell the pet hit with to cover it.
local PET_CLASS = { HUNTER = true, WARLOCK = true }
local function PetOwner(recap, source)
    if not source then return nil end
    for _, e in ipairs(recap.enemies) do
        if e.name == source then return nil end -- not a pet
    end
    local owner
    for _, e in ipairs(recap.enemies) do
        if not e.pet and PET_CLASS[e.class] then
            local need, fits = {}, true
            for _, h in ipairs(recap.deathHits or {}) do
                if h.source == source or h.source == e.name then
                    if h.id and h.amount then
                        need[h.id] = (need[h.id] or 0) + h.amount
                    elseif h.source == source then
                        fits = false
                    end
                end
            end
            for _, sp in ipairs(e.spells) do
                if need[sp.id] and sp.amount >= need[sp.id] then need[sp.id] = nil end
            end
            for _, h in ipairs(recap.deathHits or {}) do
                if h.source == source and need[h.id] then fits = false end
            end
            if fits then
                if owner then return nil end
                owner = e
            end
        end
    end
    return owner
end
ns.PetOwner = PetOwner

-- Was your cast aimed at this enemy? Fights saved by an earlier version don't say
-- who you had targeted: there, only whether you hurt them is known.
local function AimedAt(recap, c, e)
    if c.guid ~= nil and e.guid then return c.guid == e.guid end
    return ns.DamageTo(recap, e) > 0
end

-- Neighbouring saved hits alike (one school, the same player) become one row. Live
-- ones keep their own row, for the amount. So do neighbouring attacks that didn't
-- land the same way on the same player, live or not.
local function Same(c, p)
    if c.kind ~= p.kind or c.held ~= p.held then return false end
    if c.kind == "struck" or c.kind == "hitThem" then
        return not (c.live or p.live) and c.who == p.who
            and c.school == p.school and c.crit == p.crit and c.partial == p.partial
    end
    return c.kind == "avoid" and c.action == p.action and c.who == p.who and c.you == p.you and c.bySpell == p.bySpell
end

local function GroupHits(events)
    local out = {}
    for _, c in ipairs(events) do
        local p = out[#out]
        if p and Same(c, p) then
            p.count, p.last = (p.count or 1) + 1, c.t
        else
            out[#out + 1] = c
        end
    end
    return out
end

-- Everything in the fight, in order. Each event gets who: the enemy it's from,
-- nil if the game didn't say, and mine for yours. With focus, only that enemy's and
-- those nobody is known for.
local function Timeline(recap, withMine)
    local live, out, theirs = ns.live[recap], {}, 0
    local alone = Players(recap) == 1
    local function add(c, who, source)
        local copy = {}
        for k, v in pairs(c) do copy[k] = v end
        copy.who, copy.source, copy.order = who, source, #out + 1
        out[#out + 1] = copy
        if not c.mine and c.kind ~= "death" and c.kind ~= "cc" and c.kind ~= "free" and c.kind ~= "hitThem" then theirs = theirs + 1 end
        return copy
    end
    local diedAt = recap.diedAt or recap.duration or 0
    -- the death recap has the last hits again, with their spells. Its times can be a
    -- second off, so they're matched by how many there are.
    local keep = 0
    for _, c in ipairs(live and live.casts or recap.casts or {}) do
        if c.kind == "struck" then keep = keep + 1 end
    end
    for _, h in ipairs(recap.deathHits or {}) do
        if diedAt - (h.before or 0) > -6 then keep = keep - 1 end
    end
    local timed = {} -- "spellID:name" of the enemy buffs with a time
    for _, c in ipairs(live and live.casts or recap.casts or {}) do
        local who
        for _, e in ipairs(recap.enemies) do
            if IsFrom(c, e) then who = e break end
        end
        local id = c.id or ns.Plain(c.spell)
        if who and c.kind == "buff" and id then timed[id .. ":" .. who.name] = true end
        local unknown = (c.kind == "debuff" or c.kind == "struck" or c.you) and not c.guid
        if unknown and alone then who = ns.MainEnemy(recap) end
        local again = false
        if c.kind == "struck" then
            again = keep <= 0
            keep = keep - 1
        end
        -- casts by players who weren't in this fight are left out. Your hits on them
        -- show with your attacks.
        local yours = c.kind == "hitThem" or (c.kind == "avoid" and not c.you) -- you acted
        if not again and (who or unknown) and (not focus or not who or who == focus)
            and (withMine or c.kind ~= "hitThem") then
            local copy = add(c, who)
            copy.live = live ~= nil
            copy.yours = yours or nil
        end
    end
    for _, h in ipairs(recap.deathHits or {}) do
        local t, who = diedAt - (h.before or 0), nil
        for _, e in ipairs(recap.enemies) do
            if e.name == h.source then who = e break end
        end
        local pet
        if not who then
            who = PetOwner(recap, h.source)
            pet = who and h.source
        end
        if t > -6 and (not focus or not who or who == focus) then
            add({ t = t, kind = "hit", spell = h.id, text = h.name, amount = h.amount, overkill = h.overkill, pet = pet }, who, h.source)
        end
    end
    -- crowd control on you: the game doesn't say whose, so it shows for every enemy
    for _, c in ipairs(live and live.cc or recap.cc or {}) do
        add({ t = c.t, seq = -0.5, kind = "cc", dur = c.dur, icon = c.icon, text = c.text, drawable = c.drawable, type = c.type, spell = c.spell },
            alone and ns.MainEnemy(recap) or nil).live = live ~= nil and live.cc ~= nil
    end
    local spans = live and live.ccSpans or recap.ccSpans or {}
    for _, s in ipairs(spans) do
        if s.freed and not (recap.outcome == "died" and s.to > diedAt - 0.2) then
            add({ t = s.to, seq = 1e7, kind = "free" })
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
            if not focus or AimedAt(recap, c, focus) then
                add({ t = c.t, seq = c.seq, spell = c.spell, mine = true })
            end
        end
    end
    table.sort(out, function(a, b)
        if a.t ~= b.t then return a.t < b.t end
        if (a.seq or 0) ~= (b.seq or 0) then return (a.seq or 0) < (b.seq or 0) end
        return a.order < b.order
    end)
    for _, c in ipairs(out) do
        for _, s in ipairs(spans) do
            local slack = c.kind == "death" and 0.2 or 0.05
            if not c.phase and c.kind ~= "free" and c.t >= s.from - 0.05 and c.t <= s.to + slack then c.held = true end
        end
    end
    return GroupHits(out), theirs
end

local MY_NOTE = "Your spells cover everyone you hit, not only these enemies."
local opened = setmetatable({}, { __mode = "k" }) -- enemy, or the fight for you -> are its spells showing?

-- A damage meter: you, then each enemy with the damage each way. The + shows spells.
-- Click an enemy to show only them.
local function DrawMeter(y, recap, many)
    local rows, mine, top = {}, 0, 0
    for i, e in ipairs(recap.enemies) do
        if not focus or e == focus then mine = mine + ns.DamageTo(recap, e) end
        top = math.max(top, e.total)
        rows[i] = { key = e, e = e, order = i, class = e.class, total = e.total, spells = e.spells }
    end
    table.sort(rows, function(a, b)
        if a.total ~= b.total then return a.total > b.total end
        return a.order < b.order
    end)
    local spells = {}
    for _, sp in ipairs(recap.mySpells or {}) do
        -- an earlier version saved ID 0: a total with no spell
        if sp.id ~= 0 then spells[#spells + 1] = sp end
    end
    local _, myClass = UnitClass("player")
    local covers = #spells > 0 and (recap.mySpellsAll or focus) and true or false
    table.insert(rows, 1, { key = recap, class = myClass, total = mine, spells = spells })
    top = math.max(top, mine)
    local seconds = math.max(1, recap.duration or 1)

    for _, x in ipairs(rows) do
        local e, r, title, record, _ = x.e, nil, nil, nil, nil
        if e then title, _, record = ns.Rival(e) end
        r, y = win.pool.Row(y)
        y = y + 16 -- 36 tall, with a gap
        r:SetHeight(36)
        ns.SetClassIcon(r.icon, x.class)
        r.icon:SetSize(28, 28)
        local cr, cg, cb = ns.ClassColor(x.class)
        ns.TintRow(r, cr, cg, cb, 0.12)
        ns.BarRow(r, cr, cg, cb, top > 0 and x.total / top or 0, 0.45)
        local valueW = 140
        local textW = win.contentWidth - 42 - valueW - 34
        r.name:SetFontObject("GameFontNormal")
        r.name:ClearAllPoints()
        r.name:SetPoint("TOPLEFT", 42, 0)
        r.name:SetWidth(textW)
        r.sub:ClearAllPoints()
        r.sub:SetPoint("TOPLEFT", 42, -15)
        r.sub:SetWidth(textW)
        r.value:ClearAllPoints()
        r.value:SetPoint("TOPRIGHT", -28, 0)
        r.value:SetWidth(valueW)
        r.lead:ClearAllPoints()
        r.lead:SetPoint("TOPRIGHT", -28, -15)
        r.lead:SetWidth(valueW)
        local rate = "  |cffcccccc(" .. ns.Num(x.total / seconds) .. "/s)|r"
        if e then
            local end_ = recap.outcome == "died" and recap.killer == e.name and "  |cffff5050killed you|r"
                or e.dead and (e.killedByYou and "  |cff50ff50killed|r" or "  |cff50ff50died|r") or ""
            r.name:SetText(ns.EnemyName(e) .. ns.RivalIconText(e) .. end_)
            r.sub:SetText(ns.EnemyKind(e))
            r.value:SetText(ns.Num(x.total) .. " to you" .. rate)
            r.lead:SetText(e.pet and "" or ns.Num(ns.DamageTo(recap, e)) .. " from you")
        else
            r.name:SetText("|c" .. ns.ClassHex(x.class) .. "You|r")
            r.sub:SetText(ns.ClassName(x.class))
            r.value:SetText(ns.Num(x.total) .. " to them" .. rate)
        end
        if e and many then
            local alpha = (not focus or focus == e) and 1 or 0.4
            local hint = focus == e and "Click to show everyone" or "Click to show only " .. LogName(e)
            r:SetAlpha(alpha)
            r.onEnter = function()
                r:SetAlpha(1)
                r.sub:SetText("|cff50ff50" .. hint .. "|r")
                GameTooltip:SetText(ns.EnemyName(e))
                if title then ns.AddRivalLines(title, record) end
                GameTooltip:AddLine(hint .. ".", 0.3, 1, 0.3)
                if focus ~= e then GameTooltip:AddLine("Their log, what nobody is known for, and your attacks while you had them targeted.", 0.8, 0.8, 0.8, true) end
            end
            r.onLeave = function()
                r:SetAlpha(alpha)
                r.sub:SetText(ns.EnemyKind(e))
            end
            r.onClick = function()
                if focus == e then focus = nil else focus = e end
                win.ScrollToTop()
                ns.RefreshWindow()
            end
        else
            r.hl:Hide()
            if title then
                r.onEnter = function()
                    GameTooltip:SetText(ns.EnemyName(e))
                    ns.AddRivalLines(title, record)
                end
            end
        end
        if #x.spells > 0 then
            local open = opened[x.key]
            if open == nil then open = e ~= nil and not many end
            ns.RowFold(r, not open, function()
                opened[x.key] = not open
                ns.RefreshWindow()
            end)
            if open then
                for _, sp in ipairs(x.spells) do
                    y = DamageRow(y, sp, x.spells, e and EnemyNote(sp) or not e and covers and MY_NOTE or nil, x.class, top)
                end
                y = y + 2
            end
        end
        if not e then -- a faint line under you, as you aren't ordered with the rest
            local half = win.contentWidth / 2
            for i, line in ipairs(win.divider) do
                line:ClearAllPoints()
                line:SetPoint("TOPLEFT", (i - 1) * half, -(y + 4))
                line:SetWidth(half)
            end
            y = y + 11
        end
    end
    local _
    if recap.unattributed then
        _, y = win.pool.Text(y, "GameFontDisableSmall", ns.Num(recap.unattributed) .. " damage came from attackers the game's meter didn't name.")
    end
    if recap.hidden then
        _, y = win.pool.Text(y, "GameFontDisableSmall", recap.hidden .. " spell(s) were hidden by the game.")
    end
    local hid = {}
    for _, e in ipairs(recap.enemies) do
        if e.buffsHidden and (not focus or focus == e) then hid[#hid + 1] = LogName(e) end
    end
    if #hid > 0 then
        local names = #hid == 1 and hid[1] or table.concat(hid, ", ", 1, #hid - 1) .. " and " .. hid[#hid]
        _, y = win.pool.Text(y, "GameFontDisableSmall", "The game hid the buffs of " .. names
            .. " in combat, so a defensive such as a bubble may be missing from the log.")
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
    if theirs == 0 then _, y = win.pool.Text(y, "GameFontDisableSmall", "No times for this fight. Press + on an enemy to see what hit you.") end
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

---------------------------------------------------------------------------
-- The windows
---------------------------------------------------------------------------
local function When(recap) return date("%d %b %H:%M", recap.when) end

-- Wider for both sides and for several enemies. The left edge stays put.
local function SetLayout(sided, many)
    local w = sided and (many and 680 or 600) or (many and 500 or 470)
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
    win.SetFullWidth(w)
end

local function BuildFight()
    local f = ns.CreatePanel("JdruPostmortemFrame", 470, FIGHT_H)
    f.width = 470
    f:SetPoint("TOPLEFT", UIParent, "CENTER", 30, 290)
    f.head:SetWidth(232)
    f.sub:SetWidth(232)
    -- the share string, for someone else's Import
    local export = ns.CreateButton(f, "Export", 60, function() ns.ShowShare(shown) end)
    export:SetPoint("TOPRIGHT", -14, -33)
    local check = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
    check:SetSize(24, 24)
    check:SetPoint("TOPRIGHT", -170, -32)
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
    -- the headline's rival; clicks and drags go through to the window
    local hover = CreateFrame("Frame", nil, f)
    hover:SetPoint("TOPLEFT", f.head)
    hover:SetPoint("BOTTOMRIGHT", f.sub)
    hover:SetScript("OnEnter", function(self)
        local e = shown and ns.MainEnemy(shown)
        if not e then return end
        local title, _, record = ns.Rival(e)
        if not title then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
        GameTooltip:SetText(ns.EnemyName(e))
        ns.AddRivalLines(title, record)
        GameTooltip:Show()
    end)
    hover:SetScript("OnLeave", function() GameTooltip:Hide() end)
    hover:EnableMouse(true)
    if hover.SetMouseClickEnabled then hover:SetMouseClickEnabled(false) end
    ns.AddScroll(f, FIGHT_H)
    f.pool = ns.CreatePool(f.content, f.contentWidth)
    f.secretPool = ns.CreatePool(f.content, f.contentWidth)
    f.sections, f.cards, f.spine, f.divider = {}, {}, {}, {}
    for i = 1, 2 do -- fades out at both ends
        local line, c = f.content:CreateTexture(nil, "ARTWORK"), ns.THEME.copper
        local a, b = CreateColor(c[1], c[2], c[3], 0), CreateColor(c[1], c[2], c[3], 0.6)
        if i == 2 then a, b = b, a end
        line:SetHeight(1.5)
        line:SetColorTexture(1, 1, 1, 1)
        if not ns.Try(line.SetGradient, line, "HORIZONTAL", a, b) then line:SetColorTexture(c[1], c[2], c[3], 0.4) end
        f.divider[i] = line
    end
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
    f.portrait:SetTexture(ns.AddonIcon())
    f.portrait:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    f.head:SetWidth(LIST_W - 160)
    f.sub:SetWidth(LIST_W - 160)
    -- someone else's fight, shown but not saved
    local import = ns.CreateButton(f, "Import", 60, function() ns.ShowImport() end)
    import:SetPoint("TOPRIGHT", -14, -33)
    -- the pages: bookmarks down the right edge (Bookmark.lua), the open one lit
    f.page = "fights"
    f.tabs = {}
    local function Tab(i, page, icon, label, hint)
        local b = ns.CreateBookmark(f, "RIGHT", function()
            if f.page == page then return end
            f.page = page
            f.stats = page == "stats" -- the title's ladder shows only there
            f.ShowTab()
            f.ScrollToTop()
            ns.RefreshWindow()
        end)
        b:SetPoint("LEFT", f, "TOPRIGHT", 0, -70 - (i - 1) * 50)
        b.label, b.hint = label, hint
        if type(icon) == "table" then -- atlases to try, then a file
            local found
            for _, atlas in ipairs(icon) do
                if not found and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas) then
                    b.icon:SetAtlas(atlas)
                    found = true
                end
            end
            if not found then b.icon:SetTexture(icon.file) end
        else
            b.icon:SetTexture(icon)
        end
        f.tabs[page] = b
    end
    local function Count(n, one, many) return n .. " " .. (n == 1 and one or many) end
    Tab(1, "fights", ns.ADDON_ICON, "Your fights", function()
        return #ns.Fights() > 0 and Count(#ns.Fights(), "fight", "fights") .. " saved" or "None yet"
    end)
    Tab(2, "stats", "Interface\\Icons\\INV_Scroll_03", "Your stats", function()
        return ns.MyTitle() or "No fights yet"
    end)
    -- the game's Social button, else a square icon of friends
    Tab(3, "friends", { "UI-HUD-MicroMenu-SocialJournal-Up", file = "Interface\\Icons\\Achievement_GuildPerk_EverybodysFriend" },
        "Friends with Postmortem", function()
        return Count(#ns.FriendsWithPostmortem(), "online", "online")
    end)
    function f.ShowTab()
        for page, b in pairs(f.tabs) do b:SetSelected(f.page == page) end
    end
    f.ShowTab()
    -- the title's ladder; clicks and drags go through to the window
    local hover = CreateFrame("Frame", nil, f)
    hover:SetPoint("TOPLEFT", f.head)
    hover:SetPoint("BOTTOMRIGHT", f.sub)
    hover:SetScript("OnEnter", function(self)
        if not (f.stats and f.title) then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
        f.AddLadder(f.title)
        GameTooltip:Show()
    end)
    hover:SetScript("OnLeave", function() GameTooltip:Hide() end)
    hover:EnableMouse(true)
    if hover.SetMouseClickEnabled then hover:SetMouseClickEnabled(false) end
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

-- The enemy the fight is about, and "and 2 more" for the rest
local function Names(recap)
    local e = ns.MainEnemy(recap)
    local more = (Players(recap) == 0 and #recap.enemies or Players(recap)) - 1
    return ns.ClassIconText(e.class) .. ns.EnemyName(e) .. ns.RivalIconText(e)
        .. (more > 0 and "  |cff999999and " .. more .. " more|r" or "")
end

-- Everyone in a fight, for its row's tooltip
local function AddWho(recap)
    GameTooltip:SetText("Who was there")
    local petsOnly = Players(recap) == 0
    for _, e in ipairs(recap.enemies) do
        if petsOnly or not e.pet then
            GameTooltip:AddDoubleLine(ns.ClassIconText(e.class) .. ns.EnemyName(e) .. ns.RivalIconText(e), ns.EnemyKind(e), 1, 1, 1, 0.6, 0.6, 0.6)
            local title, _, record = ns.Rival(e)
            if title then
                GameTooltip:AddLine(string.format("    %s: |cff50ff50%d won|r, |cffff5050%d lost|r", title, record.won, record.lost), 1, 0.3, 0.3)
            end
        end
    end
    GameTooltip:AddLine("Click for the fight.", 0.5, 0.5, 0.5)
end

-- Titles for how it's going: the first whose test passes. rank: its place on the
-- ladder, worst first; the side titles have none.
local CHICKEN = "Certified Chicken"
local TITLES = {
    -- before all the others: being caught at it outweighs anything else you've done
    { name = CHICKEN, rule = "3+ kills of players 10+ levels below you, a quarter of your kills",
        test = function(s, kills) return (s.lowKills or 0) >= 3 and s.lowKills * 4 >= kills end },
    { name = "Professional Victim", rank = 1, rule = "3+ deaths, and 3 or more per kill",
        test = function(_, kills, deaths) return deaths >= 3 and deaths >= 3 * kills end },
    { name = "Public Menace", rank = 6, rule = "3+ kills, and 3 or more per death",
        test = function(_, kills, deaths) return kills >= 3 and kills >= 3 * deaths end },
    { name = "Crowd Control Enthusiast", rule = "CC'd for over a third of combat",
        test = function(s) return s.seconds > 0 and s.cc / s.seconds > 1 / 3 end },
    { name = "Magnet for Trouble", rule = "3+ fights, outnumbered in over half",
        test = function(s) return s.fights >= 3 and (s.outnumbered or 0) * 2 > s.fights end },
    { name = "Slightly Dangerous", rank = 5, rule = "More kills than deaths", test = function(_, kills, deaths) return kills > deaths end },
    { name = "Good Sport", rank = 2, rule = "More deaths than kills", test = function(_, kills, deaths) return deaths > kills end },
    { name = "Perfectly Balanced", rank = 4, rule = "As many kills as deaths", test = function(_, kills) return kills > 0 end },
    { name = "Just Passing Through", rank = 3, rule = "No kills, no deaths", test = function() return true end },
}

local function StatsTitle(s)
    for _, t in ipairs(TITLES) do
        if t.test(s, s.kills or 0, s.deaths or 0) then return t.name end
    end
end

-- Your title by your saved fights, never made-up ones; nil before your first fight
function ns.MyTitle()
    local s = ns.Stats(true)
    return (s.fights or 0) > 0 and StatsTitle(s) or nil
end

-- Is this one of the titles? A friend's is taken only if it is.
function ns.IsTitle(name)
    for _, t in ipairs(TITLES) do
        if t.name == name then return true end
    end
    return false
end

-- Do you hold "Certified Chicken"?
function ns.IsChicken()
    if not ns.db then return false end
    local s = ns.Stats()
    return (s.fights or 0) > 0 and StatsTitle(s) == CHICKEN
end

-- The addon's icon: a chicken while you hold the title
function ns.AddonIcon() return ns.IsChicken() and ns.CHICKEN_ICON or ns.ADDON_ICON end

-- The minimap button's tooltip says so too (Minimap.lua calls it)
function ns.MinimapTooltip(tooltip)
    if ns.IsChicken() then tooltip:AddLine("Certified Chicken: you keep killing players far below your level.", 1, 0.3, 0.3, true) end
end

-- Puts the right icon on the fight list and the minimap button
function ns.UpdateChicken()
    local icon = ns.AddonIcon()
    if list then list.portrait:SetTexture(icon) end
    if ns.SetMinimapIcon then ns.SetMinimapIcon(icon) end
    ns.CheckFriendsTitle() -- friends with Postmortem hear of a new title
end

-- The tooltip on the title: best at the top, the side titles below
local function AddLadder(mine)
    GameTooltip:SetText("Titles")
    local function line(t)
        local on = t.name == mine
        GameTooltip:AddDoubleLine(t.name, t.rule, on and 1 or 0.6, on and 0.82 or 0.6, on and 0 or 0.6, on and 1 or 0.5, on and 1 or 0.5, on and 1 or 0.5)
    end
    for rank = 6, 1, -1 do
        for _, t in ipairs(TITLES) do
            if t.rank == rank then line(t) end
        end
    end
    GameTooltip:AddLine(" ")
    for _, t in ipairs(TITLES) do
        if not t.rank then line(t) end
    end
end
-- The key with the highest count, and the count
local function Top(counts)
    local key, n
    for k, v in pairs(counts or {}) do
        if not n or v > n or (v == n and k < key) then key, n = k, v end
    end
    return key, n
end

local function Plural(n, one, many) return n .. " " .. (n == 1 and one or many) end

-- While made-up fights are showing, says so above them. Returns the y below it.
local function SampleNote(y)
    if not ns.samples then return y end
    local note
    note, y = list.pool.Text(y, "GameFontNormalSmall", "Test fights. Your real ones are still saved, and come back after a /reload or your next fight.")
    local c = ns.THEME.copper
    ns.TintRow(note, c[1], c[2], c[3], 0.25)
    return y + 6
end

-- A row of the stats or friends page at y. Returns the y below it. icon: a spell ID,
-- a name, or a class. joke: shown under the label if it's earned.
local function StatRow(y, icon, label, value, joke)
    local r
    r, y = list.pool.Row(y)
    r:SetHeight(34)
    y = y + 14
    r.hl:Hide()
    if type(icon) == "number" then
        r.icon:SetTexture(ns.SpellIcon(icon))
    elseif LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[icon] then
        ns.SetClassIcon(r.icon, icon)
    else
        r.icon:SetTexture("Interface\\Icons\\" .. icon)
    end
    r.icon:SetSize(26, 26)
    r.name:SetFontObject("GameFontNormal")
    r.name:ClearAllPoints()
    r.name:SetPoint("LEFT", 40, joke and 7 or 0)
    r.name:SetWidth(150)
    r.name:SetText(label)
    r.sub:ClearAllPoints()
    r.sub:SetPoint("LEFT", 40, -7)
    r.sub:SetWidth(200)
    r.sub:SetText(joke or "")
    r.value:SetWidth(list.contentWidth - 200)
    r.value:SetText(value)
    local c = ns.THEME.copper
    ns.TintRow(r, c[1], c[2], c[3], 0.15)
    return y
end

local function RefreshStats()
    local s = ns.Stats()
    list.title = (s.fights or 0) > 0 and StatsTitle(s) or nil
    list.AddLadder = AddLadder
    list.head:SetText(list.title or "Your stats")
    list.sub:SetText((s.fights or 0) > 0 and Plural(s.fights, "fight", "fights") or "")
    list.Fit(function()
        local y, _ = 0, nil
        list.pool.Reset()
        list.pool.SetWidth(list.contentWidth)
        local function add(...) y = StatRow(y, ...) end
        if not s.fights then
            _, y = list.pool.Text(y, "GameFontHighlight", "No stats yet. Go and fight someone.")
            return y + 6
        end
        y = SampleNote(y)
        local function Spell(x) return (x.id and ns.SpellName(x.id) or x.name or "?") .. ", " .. ns.Num(x.amount) end
        local kills, deaths = s.kills or 0, s.deaths or 0
        add("Ability_DualWield", "Record", "|cff50ff50" .. Plural(kills, "kill", "kills") .. "|r, |cffff5050" .. Plural(deaths, "death", "deaths") .. "|r")
        if (s.lowKills or 0) > 0 then
            add("Spell_Magic_PolymorphChicken", "Lowbie kills", s.lowKills .. " of " .. Plural(kills, "kill", "kills"),
                list.title == CHICKEN and "Bawk bawk. Try someone your own level." or nil)
        end
        local e, _, record = ns.Nemesis()
        if e then
            add("Spell_Shadow_DeathScream", "Nemesis", ns.EnemyName(e) .. ns.RivalIconText(e) .. "  " .. record.won .. " won, " .. record.lost .. " lost",
                record.lost >= 2 and record.won == 0 and "It's getting personal." or nil)
        end
        local class, n = Top(s.classes)
        if class then add(class, "Scariest class", "|c" .. ns.ClassHex(class) .. ns.ClassName(class) .. "|r, " .. n .. " of " .. Plural(deaths, "death", "deaths")) end
        if s.outnumbered then
            add("Ability_Warrior_BattleShout", "Outnumbered", s.outnumbered .. " of " .. Plural(s.fights, "fight", "fights") .. ", worst 1v" .. s.worst,
                s.worst >= 3 and "Nobody said it'd be fair." or nil)
        end
        if s.cc > 0 and s.seconds > 0 then
            local share = math.min(100, math.floor(s.cc / s.seconds * 100 + 0.5))
            add("Spell_Nature_Polymorph", "Time spent CC'd", string.format("%.1fs, %d%% of combat", s.cc, share), share > 33 and "Sit. Stay." or nil)
        end
        if s.hit then add(s.hit.id or "Ability_MeleeDamage", "Biggest hit taken", Spell(s.hit)) end
        if s.over then add(s.over.id or "Ability_MeleeDamage", "Most overkill", Spell(s.over), s.over.amount >= 300 and "They really meant it." or nil) end
        if s.quickest then add("Ability_Rogue_Sprint", "Quickest death", string.format("%.1fs", s.quickest), s.quickest < 10 and "Blink and you missed it." or nil) end
        if s.longest then add("INV_Misc_PocketWatch_01", "Longest fight", string.format("%.0fs", s.longest)) end
        add("Ability_MeleeDamage", "Damage", ns.Num(s.taken or 0) .. " taken, " .. ns.Num(s.dealt or 0) .. " dealt")
        local zone, z = Top(s.zones)
        if zone then add("INV_Misc_Map_01", "Danger zone", zone .. ", " .. Plural(z, "death", "deaths"), z >= 3 and "Maybe take the long way round." or nil) end
        return y + 6
    end)
end

-- Friends online who have Postmortem, and their titles (Friends.lua)
local function RefreshFriends()
    local all = ns.FriendsWithPostmortem()
    list.head:SetText("Friends")
    list.sub:SetText(#all .. " online with Postmortem")
    list.Fit(function()
        local y, _ = 0, nil
        list.pool.Reset()
        list.pool.SetWidth(list.contentWidth)
        if #all == 0 then
            _, y = list.pool.Text(y, "GameFontHighlight", "None online. Friends show here when they have Postmortem too, in-game or on Battle.net, with their titles.")
        end
        for _, f in ipairs(all) do
            y = StatRow(y, f.class or "Achievement_GuildPerk_EverybodysFriend", "|c" .. ns.ClassHex(f.class) .. f.name .. "|r", ns.FriendTitleText(f))
        end
        return y + 6
    end)
end

-- A friend's title arrived: redraw the friends if they're on show
function ns.RefreshFriendsPage()
    if list and list:IsShown() and list.page == "friends" then RefreshFriends() end
end

local function RefreshList()
    ns.UpdateChicken() -- a new fight or a clear can change your title
    if not (list and list:IsShown()) then return end
    local y, r, _
    if list.page == "stats" then return RefreshStats() end
    if list.page == "friends" then return RefreshFriends() end
    list.head:SetText("Your fights")
    list.sub:SetText(#ns.Fights() > 0 and (#ns.Fights() .. " saved") or "")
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
        r.name:SetPoint("LEFT", 100, 0)
        r.name:SetSize(list.contentWidth - 100 - 96, 24) -- one line: long names end in "..."
        r.name:SetText(Names(recap))
        r:SetHeight(24)
        y = y + 4
        if recap.outcome == "died" then
            ns.TintRow(r, 1, 0.25, 0.25, 0.22)
        elseif recap.outcome == "killed" then
            ns.TintRow(r, 0.25, 1, 0.25, 0.16)
        else
            ns.TintRow(r, 0.6, 0.6, 0.6, 0.12)
        end
        r.onEnter = function() AddWho(recap) end
        r.onClick = function() ns.ShowWindow(recap) end
    end
    list.Fit(function()
        y = 0
        list.pool.Reset()
        list.pool.SetWidth(list.contentWidth)
        local state = ns.MeterState()
        list.meter = list.meter or ns.CreateButton(list.content, "Turn on", 80, ns.MeterButton)
        list.meter:SetFrameLevel(list.content:GetFrameLevel() + 5) -- above the rows
        list.meter:Hide()
        if state ~= "on" then
            local note
            note, y = list.pool.Text(y, "GameFontNormal", state == "off" and "|cffff5050The damage meter is off, so fights aren't recorded.|r"
                or "|cffff5050This game has no damage meter, so fights can't be recorded.|r")
            note.name:SetWidth(list.contentWidth - 100)
            ns.TintRow(note, 1, 0.2, 0.2, 0.25)
            if state == "off" then
                list.meter:ClearAllPoints()
                list.meter:SetPoint("RIGHT", note, "RIGHT", -4, 0)
                list.meter:Show()
            end
            y = y + 6
        end
        y = SampleNote(y)
        for _, recap in ipairs(ns.Fights()) do add(recap) end
        if #ns.Fights() == 0 then
            _, y = list.pool.Text(y, "GameFontHighlight", "No fights yet. One is saved after you fight an enemy player.")
        end
        return y + 6
    end)
end

-- A section's title. Returns the y below it.
local function Section(y, key, text)
    local b = win.sections[key] or ns.CreateSection(win.content)
    win.sections[key] = b
    return b.Draw(y, win.contentWidth, text)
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
    local recap, sided = shown, ns.db.showMine
    local many = #recap.enemies > 1
    local class = ns.MainEnemy(recap).class
    ns.SetClassIcon(win.portrait, class)
    win.Glow(ns.ClassColor(class))
    win.head:SetText(ns.Headline(recap))
    win.sub:SetText((recap.imported and "Imported, not saved. " or "") .. (recap.zone and (recap.zone .. ", ") or "") .. When(recap)
        .. ((recap.ccSeconds or 0) > 0 and ", " .. recap.ccSeconds .. "s CC'd" or ""))
    win.check:SetChecked(sided)
    SetLayout(sided, many)
    local title = "Log" .. (focus and ": only " .. ns.EnemyName(focus) or "")
    win.Fit(function()
        local y = 0
        win.pool.Reset()
        win.secretPool.Reset()
        win.pool.SetWidth(win.contentWidth)
        win.secretPool.SetWidth(win.contentWidth)
        y = DrawMeter(y, recap, many)
        Card("people", 0, y - 4)
        y = Section(y, "log", title)
        return DrawTimeline(y, recap, sided, many) + 6
    end)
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
    shown, focus, ns.samples = nil, nil, nil
    RefreshList()
end
