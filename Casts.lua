--[[ Jdru Postmortem: Casts.lua

A timeline of what enemy players cast near you. Their spell IDs are secret, so
the addon can't tell which spell a cast was: it keeps the secret and draws its
icon and name afterwards, which the game allows. None of it can be saved.

Also keeps your own casts that an enemy interrupted, which aren't secret.
]]

local _, ns = ...

local Plain, Call = ns.Plain, ns.Call
local PRE_FIGHT = 6     -- seconds before combat that still count (openers, buffs)
local MAX_CASTS = 400

local buffer = {}       -- recent enemy casts: { at, guid, name, class, spell, kind }
local interrupts = {}   -- your casts that were interrupted: { at, guid, id }
local thisFrame = {}    -- guid -> { at, unit }: which unit token spoke first

local KIND = {
    UNIT_SPELLCAST_SUCCEEDED = "cast",
    UNIT_SPELLCAST_START = "start",
    UNIT_SPELLCAST_INTERRUPTED = "stopped",
}

-- One enemy can be target, focus and a nameplate at once, and each sends the
-- event. Only the first token heard from in a frame counts.
local function IsRepeat(guid, unit, now)
    local s = thisFrame[guid]
    if s and s.at == now then return s.unit ~= unit end
    thisFrame[guid] = { at = now, unit = unit }
    return false
end

local function OnEnemyCast(event, unit, spell)
    if not (Call(UnitIsPlayer, unit) and Call(UnitCanAttack, "player", unit)) then return end
    local guid = Call(UnitGUID, unit)
    if type(guid) ~= "string" then return ns.DiagCount("enemy casts skipped (hidden caster)") end
    local now = GetTime()
    if IsRepeat(guid, unit, now) then return end
    local ok, _, class = pcall(UnitClass, unit)
    if #buffer >= MAX_CASTS then table.remove(buffer, 1) end
    buffer[#buffer + 1] = {
        at = now, guid = guid, name = Call(UnitName, unit), class = ok and Plain(class) or nil,
        spell = spell, -- may be secret: never compare or save it
        kind = KIND[event],
    }
    ns.DiagCount(ns.IsSecret(spell) and "enemy casts seen (hidden spell)" or "enemy casts seen (readable spell)")
end

local function OnMyInterrupt(spell, by)
    by = Plain(by)
    if type(by) ~= "string" or by == "" or by == Call(UnitGUID, "player") then return end
    interrupts[#interrupts + 1] = { at = GetTime(), guid = by, id = Plain(spell) }
    ns.DiagCount("your casts interrupted (by a known unit)")
end

local ev = CreateFrame("Frame")
ns.RegisterEvents(ev, "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_CHANNEL_STOP")
ev:SetScript("OnEvent", function(_, event, unit, _, spell, by)
    unit = Plain(unit)
    if type(unit) ~= "string" or not ns.db then return end
    if unit == "player" then
        if event == "UNIT_SPELLCAST_INTERRUPTED" or event == "UNIT_SPELLCAST_CHANNEL_STOP" then OnMyInterrupt(spell, by) end
    elseif KIND[event] then
        OnEnemyCast(event, unit, spell)
    end
end)

-- The casts and interrupts of a fight, with t: seconds into the fight
function ns.CollectCasts(from, to)
    local casts, stopped = {}, {}
    for _, c in ipairs(buffer) do
        if c.at >= from - PRE_FIGHT and c.at <= to + 1 then
            casts[#casts + 1] = { t = c.at - from, guid = c.guid, name = c.name, class = c.class, spell = c.spell, kind = c.kind }
        end
    end
    for _, i in ipairs(interrupts) do
        if i.at >= from and i.at <= to + 1 then
            stopped[#stopped + 1] = { t = i.at - from, guid = i.guid, id = i.id }
        end
    end
    return casts, stopped
end

-- Forgets what's older than a time
function ns.TrimCasts(before)
    while buffer[1] and buffer[1].at < before do table.remove(buffer, 1) end
    while interrupts[1] and interrupts[1].at < before do table.remove(interrupts, 1) end
    wipe(thisFrame)
end
