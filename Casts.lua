--[[ Jdru Postmortem: Casts.lua

What enemy players did near you, in order: casts, channels, debuffs landing on
you, hits on you, and buffs and heals on enemies you can see. The spells are secret, so the
addon can't tell which they were: it keeps the secret and draws its icon and
name afterwards, which the game allows. A hidden spell can't be saved.

The game seems to announce only enemy casts with a cast time. The rest fill in
some of the instant ones.

Also keeps your own casts, and which of them an enemy interrupted.
]]

local _, ns = ...

local Plain, Tbl, Call, Raw = ns.Plain, ns.Tbl, ns.Call, ns.Raw
local PRE_FIGHT = 6     -- seconds before combat that still count (openers, buffs)
local MAX_EVENTS = 1000

-- What enemies did: { at, seq, guid, name, kind, spell }, or for auras
-- { at, seq, guid, name, kind, aura = true, icon, text, id }. Hits on you and heals on
-- them are { at, seq, guid, name, kind, amount, school, crit }; a hit on you can have
-- partial (BLOCK, ABSORB, RESIST). Hits on them (yours, when alone) are hitThem, the same.
-- An attack that didn't land is { at, seq, guid, name, kind, action }, or
-- { at, seq, kind, action, you = true, bySpell } when it was aimed at you.
-- kind: cast, stopped, channel, debuff, buff, struck, heal, hitThem, avoid.
-- guid is nil for a debuff the game won't say who cast. spell, icon, text and
-- amount may be secret: never compare or save them.
local buffer = {}
local mine = {}         -- your recent casts: { at, seq, spell, guid }. guid: the enemy player you had
                        -- targeted, false for none, nil if hidden
local sent = {}         -- cast ID -> that guid as the cast began
local seq = 0           -- counts events as they arrive, yours and theirs, to order those in one frame
local interrupts = {}   -- your casts that were interrupted: { at, guid, id }
local thisFrame = {}    -- guid -> { at, unit, kind }: what it did this frame
local buffReads = {}    -- each look at an enemy's buffs: { at, guid, hidden }

-- Attacks that didn't land, as the game names them. named: on an enemy, with their
-- first name; they: on the one enemy; you: aimed at you. Kept short to fit a log row.
ns.AVOIDED = {
    DODGE = { named = "%s dodged", they = "They dodged", you = "You dodged", icon = "Ability_Rogue_Feint" },
    PARRY = { named = "%s parried", they = "They parried", you = "You parried", icon = "Ability_Parry" },
    BLOCK = { named = "%s blocked", they = "They blocked", you = "You blocked", icon = "Ability_Defend" },
    MISS = { named = "Missed %s", they = "Missed them", you = "Missed you", icon = "Ability_MeleeDamage" },
    RESIST = { named = "%s resisted", they = "They resisted", you = "You resisted", icon = "Spell_Shadow_AntiShadow" },
    IMMUNE = { named = "%s immune", they = "They were immune", you = "You were immune", icon = "Spell_Holy_DivineIntervention" },
    ABSORB = { named = "%s absorbed", they = "They absorbed", you = "You absorbed", icon = "Spell_Holy_PowerWordShield" },
    EVADE = { named = "%s evaded", they = "They evaded", you = "You evaded", icon = "Ability_Rogue_Feint" },
    DEFLECT = { named = "%s deflected", they = "They deflected", you = "You deflected", icon = "Ability_Parry" },
    REFLECT = { named = "%s reflected", they = "They reflected", you = "You reflected", icon = "Spell_Frost_FrostWard" },
}

local KIND = {
    UNIT_SPELLCAST_SUCCEEDED = "cast",
    UNIT_SPELLCAST_CHANNEL_START = "channel",
    UNIT_SPELLCAST_INTERRUPTED = "stopped",
}

local function Add(list, entry)
    if #list >= MAX_EVENTS then table.remove(list, 1) end
    seq = seq + 1
    entry.seq, entry.at = seq, GetTime()
    list[#list + 1] = entry
end

-- One enemy can be target, focus and a nameplate at once, and each sends the
-- event. Only the first token heard from in a frame counts. Starting a channel
-- can also send a cast: that counts once.
local function IsRepeat(guid, unit, kind)
    local s, now = thisFrame[guid], GetTime()
    if not s or s.at ~= now then
        thisFrame[guid] = { at = now, unit = unit, kind = kind }
        return false
    end
    if s.unit ~= unit then return true end
    local both = (s.kind == "cast" and kind == "channel") or (s.kind == "channel" and kind == "cast")
    s.kind = kind
    return both
end

local function EnemyPlayer(unit)
    if not (Call(UnitIsPlayer, unit) and Call(UnitCanAttack, "player", unit)) then return nil end
    local guid = Call(UnitGUID, unit)
    return type(guid) == "string" and guid or false
end

local function OnEnemyCast(event, unit, spell)
    local guid = EnemyPlayer(unit)
    if guid == nil then return end
    if not guid then return ns.DiagCount("enemy casts skipped (hidden caster)") end
    local kind = KIND[event]
    if IsRepeat(guid, unit, kind) then return end
    Add(buffer, { guid = guid, name = Call(UnitName, unit), kind = kind, spell = spell })
    ns.DiagCount("enemy " .. kind .. "s seen (" .. (ns.IsSecret(spell) and "hidden" or "readable") .. " spell)")
end

local function OnMyInterrupt(spell, by)
    by = Plain(by)
    if type(by) ~= "string" or by == "" or by == Call(UnitGUID, "player") then return end
    interrupts[#interrupts + 1] = { at = GetTime(), guid = by, id = Plain(spell) }
    ns.DiagCount("your casts interrupted (by a known unit)")
end

local function MyTarget()
    local guid = EnemyPlayer("target")
    if guid == nil then return false end
    return guid or nil
end

local function OnCast(unit, event, cast, spell, by)
    if not ns.db then return end
    if unit ~= "player" then return OnEnemyCast(event, unit, spell) end
    if event ~= "UNIT_SPELLCAST_SUCCEEDED" then return OnMyInterrupt(spell, by) end
    cast = Plain(cast)
    local guid = cast and sent[cast]
    if guid == nil then guid = MyTarget() end
    if cast then sent[cast] = nil end
    Add(mine, { spell = spell, guid = guid })
end

-- The target can change during a cast, so it is noted as the cast starts
local starts = CreateFrame("Frame")
ns.RegisterUnitEvents(starts, "player", "UNIT_SPELLCAST_SENT")
starts:SetScript("OnEvent", function(_, _, _, _, cast)
    cast = Plain(cast)
    if cast then sent[cast] = MyTarget() end
end)

-- The event's own unit can be secret, so each unit has a frame of its own: the
-- frame says who cast.
local function Watch(unit, ...)
    local f = CreateFrame("Frame")
    ns.RegisterUnitEvents(f, unit, ...)
    f:SetScript("OnEvent", function(_, event, _, cast, spell, by) OnCast(unit, event, cast, spell, by) end)
end

local THEIRS = { "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_CHANNEL_START", "UNIT_SPELLCAST_INTERRUPTED" }
Watch("player", "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_CHANNEL_STOP")
for _, unit in ipairs({ "target", "focus" }) do Watch(unit, unpack(THEIRS)) end
for i = 1, 40 do Watch("nameplate" .. i, unpack(THEIRS)) end

---------------------------------------------------------------------------
-- Auras: new debuffs on you, new buffs on an enemy target or focus. Out of
-- combat, which auras are there isn't secret, only what they are. In combat an
-- enemy's list is usually hidden too, so their buffs then go unseen: a bubble, say.
-- Addons can't get round that. Others only hand the game a filter and let it draw.
---------------------------------------------------------------------------
local known = {} -- unit -> { [auraInstanceID] = true }: already there
local seen = {}  -- "guid:auraInstanceID" -> true: counted, so a target with a nameplate counts once
local LONG = 180 -- seconds: longer buffs are only kept if they're a cooldown or a defensive

local function AuraIDs(unit, filter)
    return Tbl(Raw(C_UnitAuras and C_UnitAuras.GetUnitAuraInstanceIDs, unit, filter))
end

-- Notes what's on a unit without counting any of it as new
local function Baseline(unit, filter)
    local set = {}
    for _, id in ipairs(AuraIDs(unit, filter) or {}) do
        id = Plain(id)
        if id then set[id] = true end
    end
    known[unit] = set
end

local function OnNewAura(unit, id, kind)
    local aura = Raw(C_UnitAuras.GetAuraDataByAuraInstanceID, unit, id)
    if type(aura) ~= "table" then return end
    local entry, source, duration = { kind = kind, aura = true }, nil, nil
    -- the fields may be secret, and so may the table itself
    local ok = ns.Try(function()
        entry.icon, entry.text, entry.id = aura.icon, aura.name, Plain(aura.spellId)
        source, duration = Plain(aura.sourceUnit), Plain(aura.duration)
    end)
    if not ok then return ns.DiagCount("new " .. kind .. "s (unreadable)") end
    if kind == "buff" then
        entry.guid = EnemyPlayer(unit)
        if not entry.guid then return end
        entry.name = Call(UnitName, unit)
        local key = entry.guid .. ":" .. id
        if seen[key] then return end
        seen[key] = true
        local long = type(duration) == "number" and (duration == 0 or duration > LONG)
        if long and not (entry.id and ns.BuffTag(entry.id)) then return end
    elseif type(source) == "string" then
        if Call(UnitIsUnit, source, "player") then return end -- your own, such as a bandage's
        if Call(UnitIsPlayer, source) == false then return end -- a mob's
        entry.guid, entry.name = Call(UnitGUID, source), Call(UnitName, source)
    end
    Add(buffer, entry)
    ns.DiagCount("new " .. kind .. "s (" .. (entry.id and "readable" or "hidden") .. " spell, "
        .. (entry.guid and "known" or "unknown") .. " caster)")
end

-- Notes whether an enemy's buffs could be read, so a recap can say when they couldn't
local function NoteBuffRead(guid, hidden)
    if #buffReads >= MAX_EVENTS then table.remove(buffReads, 1) end
    buffReads[#buffReads + 1] = { at = GetTime(), guid = guid, hidden = hidden }
end

-- What a UNIT_AURA event says changed: the added instance IDs of the wanted kind,
-- and the removed ones. Errors, or returns nil, when it can't say (no payload, a
-- full update, anything secret): the whole list is read again then.
local function Changes(info, kind)
    info = Tbl(info)
    if not info then return nil end
    local full = info.isFullUpdate
    if ns.IsSecret(full) or full then return nil end
    local added, removed = {}, {}
    if info.addedAuras ~= nil then
        local list = Tbl(info.addedAuras)
        if not list then return nil end
        for _, aura in ipairs(list) do
            aura = Tbl(aura)
            if not aura then return nil end
            local id = Plain(aura.auraInstanceID)
            local wanted = Plain(kind == "buff" and aura.isHelpful or aura.isHarmful)
            if not id or wanted == nil then return nil end
            if wanted then added[#added + 1] = id end
        end
    end
    if info.removedAuraInstanceIDs ~= nil then
        local list = Tbl(info.removedAuraInstanceIDs)
        if not list then return nil end
        for _, id in ipairs(list) do
            id = Plain(id)
            if not id then return nil end
            removed[#removed + 1] = id
        end
    end
    return added, removed
end

local function OnAuras(unit, filter, kind, info)
    if not ns.db then return end
    local old, now = known[unit], {}
    local guid = kind == "buff" and EnemyPlayer(unit)
    if kind == "buff" and not guid then return end
    -- The event says what changed: no need to read every aura again. With 40
    -- nameplates in a battleground that's most of the cost.
    if old then
        local ok, added, removed = ns.Try(Changes, info, kind)
        if ok and added then
            if guid then NoteBuffRead(guid, false) end
            for _, id in ipairs(removed) do old[id] = nil end
            for _, id in ipairs(added) do
                if not old[id] then
                    old[id] = true
                    OnNewAura(unit, id, kind)
                end
            end
            return
        end
    end
    local ids = AuraIDs(unit, filter)
    if guid then NoteBuffRead(guid, not ids) end
    if not ids then return ns.DiagCount("aura lists (hidden)") end
    known[unit] = now
    for _, id in ipairs(ids) do
        id = Plain(id)
        if id then
            now[id] = true
            if old and not old[id] then OnNewAura(unit, id, kind) end
        end
    end
end

local function WatchAuras(unit, filter, kind)
    local f = CreateFrame("Frame")
    ns.RegisterUnitEvents(f, unit, "UNIT_AURA")
    f:SetScript("OnEvent", function(_, _, _, info) OnAuras(unit, filter, kind, info) end)
end

WatchAuras("player", "HARMFUL", "debuff")
WatchAuras("target", "HELPFUL", "buff")
WatchAuras("focus", "HELPFUL", "buff")
for i = 1, 40 do WatchAuras("nameplate" .. i, "HELPFUL", "buff") end

---------------------------------------------------------------------------
-- Hits on you, heals on enemies, and attacks either way that didn't land (dodged,
-- parried, immune...). The game says when, and the school, but not the spell or
-- who attacked; the amount is secret.
---------------------------------------------------------------------------
local struck = {} -- "guid:action" -> { at, unit }: which unit token spoke first this frame
local PARTIAL = { BLOCK = true, ABSORB = true, RESIST = true } -- flags on a hit that was partly stopped

local function OnCombat(unit, action, flag, amount, school)
    if not ns.db then return end
    action = Plain(action)
    if type(action) ~= "string" then return end
    flag = Plain(flag)
    local crit = flag == "CRITICAL" or nil
    if unit == "player" then
        if action == "WOUND" then
            local partial = PARTIAL[flag] and flag or nil -- landed, but partly blocked, absorbed or resisted
            Add(buffer, { kind = "struck", amount = amount, school = Plain(school), crit = crit, partial = partial })
            return ns.DiagCount("hits on you seen" .. (partial and " (" .. partial .. ")" or ""))
        end
        if not ns.AVOIDED[action] then return end
        Add(buffer, { kind = "avoid", action = action, you = true })
        return ns.DiagCount("attacks on you that didn't land (" .. action .. ")")
    end
    local heal, hit = action == "HEAL", action == "WOUND"
    if not (heal or hit or ns.AVOIDED[action]) then return end
    local guid, now = EnemyPlayer(unit), GetTime()
    if not guid then return end
    local key = guid .. ":" .. action
    local s = struck[key]
    if s and s.at == now and s.unit ~= unit then return end
    struck[key] = { at = now, unit = unit }
    local name = Call(UnitName, unit)
    if heal then
        Add(buffer, { guid = guid, name = name, kind = "heal", amount = amount })
        return ns.DiagCount("enemy heals seen")
    end
    if hit then -- yours when you're alone; the game doesn't say whose
        Add(buffer, { guid = guid, name = name, kind = "hitThem", amount = amount, school = Plain(school), crit = crit })
        return ns.DiagCount("hits on enemies seen")
    end
    Add(buffer, { guid = guid, name = name, kind = "avoid", action = action })
    ns.DiagCount("attacks on enemies that didn't land (" .. action .. ")")
end

-- An enemy's spell on you that didn't land. UNIT_COMBAT only gives melee ones, but
-- the combat text names spells too: SPELL_RESISTED, SPELL_IMMUNE...
local SPELL_TEXT = { RESISTED = "RESIST", ABSORBED = "ABSORB", BLOCKED = "BLOCK" }
local function OnCombatText(kind)
    if not ns.db or type(kind) ~= "string" or kind:sub(1, 6) ~= "SPELL_" then return end
    local action = kind:sub(7)
    action = SPELL_TEXT[action] or action
    if not ns.AVOIDED[action] then return end
    Add(buffer, { kind = "avoid", action = action, you = true, bySpell = true })
    ns.DiagCount("spells on you that didn't land (" .. action .. ")")
end

local function WatchCombat(unit)
    local f = CreateFrame("Frame")
    ns.RegisterUnitEvents(f, unit, "UNIT_COMBAT")
    f:SetScript("OnEvent", function(_, _, _, ...) OnCombat(unit, ...) end)
end

WatchCombat("player")
WatchCombat("target")
WatchCombat("focus")
for i = 1, 40 do WatchCombat("nameplate" .. i) end

local ev = CreateFrame("Frame")
ns.RegisterEvents(ev, "PLAYER_ENTERING_WORLD", "PLAYER_TARGET_CHANGED", "PLAYER_FOCUS_CHANGED", "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED", "COMBAT_TEXT_UPDATE")

-- Every unit's casts, only to count the ones whose unit is hidden for /pm diag. That's
-- a steady stream of events in a city or battleground, so it starts only once /pm diag
-- has been opened, and runs until the next /reload.
function ns.WatchHiddenCasts()
    if ev.watchingCasts then return end
    ev.watchingCasts = ns.RegisterEvents(ev, "UNIT_SPELLCAST_SUCCEEDED") > 0
end
ev:SetScript("OnEvent", function(_, event, a)
    if event == "PLAYER_ENTERING_WORLD" then
        Baseline("player", "HARMFUL")
    elseif event == "PLAYER_TARGET_CHANGED" then
        Baseline("target", "HELPFUL")
    elseif event == "PLAYER_FOCUS_CHANGED" then
        Baseline("focus", "HELPFUL")
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        a = Plain(a)
        if type(a) == "string" and EnemyPlayer(a) then Baseline(a, "HELPFUL") end
    elseif event == "NAME_PLATE_UNIT_REMOVED" then
        a = Plain(a)
        if type(a) == "string" then known[a] = nil end
    elseif event == "COMBAT_TEXT_UPDATE" then
        -- only for /pm diag: does floating combat text reach addons, and what's in it?
        local kind = Plain(a)
        OnCombatText(kind)
        ns.DiagCount("combat text (" .. tostring(kind or "hidden type") .. ")")
        local info = Raw(C_CombatText and C_CombatText.GetCurrentEventInfo)
        ns.Diag("combat text data", ns.IsSecret(info) and "hidden" or type(info))
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" and ns.IsSecret(a) then
        ns.DiagCount("cast events with a hidden unit (since /pm diag was opened)")
    end
end)

---------------------------------------------------------------------------
-- For the recap
---------------------------------------------------------------------------
-- A fight's enemy events, interrupts on you, and your casts, in order, with
-- t: seconds into the fight
function ns.CollectCasts(from, to)
    local function window(list, start)
        local out = {}
        for _, c in ipairs(list) do
            if c.at >= start and c.at <= to + 1 then
                local copy = { t = c.at - from }
                for k, v in pairs(c) do copy[k] = v end
                out[#out + 1] = copy
            end
        end
        return out
    end
    return window(buffer, from - PRE_FIGHT), window(interrupts, from), window(mine, from - PRE_FIGHT)
end

-- How often each enemy's buffs were read and hidden in a fight: guid -> { read, hidden }
function ns.CollectBuffReads(from, to)
    local out = {}
    for _, r in ipairs(buffReads) do
        if r.at >= from and r.at <= to then
            local n = out[r.guid] or { read = 0, hidden = 0 }
            out[r.guid] = n
            if r.hidden then n.hidden = n.hidden + 1 else n.read = n.read + 1 end
        end
    end
    return out
end

-- Forgets what's older than a time
function ns.TrimCasts(before)
    while buffer[1] and buffer[1].at < before do table.remove(buffer, 1) end
    while buffReads[1] and buffReads[1].at < before do table.remove(buffReads, 1) end
    while mine[1] and mine[1].at < before do table.remove(mine, 1) end
    while interrupts[1] and interrupts[1].at < before do table.remove(interrupts, 1) end
    wipe(sent)
    wipe(thisFrame)
    wipe(struck)
    wipe(seen)
end
