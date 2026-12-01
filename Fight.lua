--[[ Jdru Postmortem: Fight.lua

Follows each fight and builds the recap afterwards. A recap is made only when
an enemy player (or their pet) hit you, or you hit an enemy player.

A fight that starts soon after another with the same enemy joins it, so a rogue
vanishing doesn't split one in two.

The meter can't be read in combat, so ended fights wait in a queue and are read
when you're out of it. Every attempt that ends is noted for /pm diag.

A saved recap:
  when, zone, duration, diedAt (seconds in), outcome ("died", "killed" or
  "fought"), killer, victim
  enemies = { { name, guid, class, level, race, pet, total, dealt, mine, spells,
                auras, debuffs, gear, dead, killedByYou, diedAt } }
  mySpells, mySpellsAll, hidden, unattributed, interrupts (yours on them)
  myCasts = { { t, seq, spell } } (those not hidden)
  casts = { { t, seq, guid, name, kind, spell or hidden = true } } (theirs)
  deathHits (oldest first), maxHealth
  ccCount, ccSeconds, interrupted = { { t, id, enemy } }
Hidden spells and CC icons can't be saved: they are in ns.live[recap].
]]

local _, ns = ...

local Plain, Call = ns.Plain, ns.Call
local READ_AT = { 0.4, 1, 2, 4, 8 }  -- seconds out of combat to try the meter
local SNAP_AT = { 0, 0.5, 1, 2, 4 }  -- seconds after combat to read buffs
local SETTLE = 5                     -- seconds for late deaths and buffs to arrive
local JOIN = 20                      -- seconds between fights that still join
local MAX_WAITING = 10
local KEEP_ATTEMPTS = 20

local fight         -- the fight going on, nil out of combat
local ended         -- the last fight that ended
local waiting = {}  -- ended fights not read yet, oldest first
local count = 0     -- fights so far
local deaths = {}   -- guid -> { at, mine }: recent player deaths

local function Latest(f) return f.id == count end

local function NewFight()
    count = count + 1
    return { id = count, from = GetTime(), snap = ns.NewSnapshot(), deathID = ns.DeathID(), sessions = {}, run = 0 }
end

local function Save(recap)
    local list = ns.db.recaps
    table.insert(list, 1, recap)
    while #list > ns.db.keep do table.remove(list) end
end

-- The fight's meter sessions, newest first
local function Sessions(f)
    local out = {}
    for id in pairs(f.sessions) do out[#out + 1] = id end
    table.sort(out, function(a, b) return a > b end)
    return out
end

local function Note(f, result)
    ns.Diag("last meter read", result)
    local list = ns.db.attempts
    table.insert(list, 1, string.format("%s  %ds fight, place %s, sessions %s: %s", date("%H:%M:%S"), f.to - f.from,
        tostring(Plain((select(2, IsInInstance())))), table.concat(Sessions(f), " "), result))
    while #list > KEEP_ATTEMPTS do table.remove(list) end
end

local function StopWaiting(f)
    f.done = true
    for i = #waiting, 1, -1 do
        if waiting[i] == f then table.remove(waiting, i) end
    end
end

-- Who died, and how it ended for you. live covers every fight joined into this.
local function SetOutcome(recap, live)
    local victim
    for _, e in ipairs(recap.enemies) do
        local d = e.guid and deaths[e.guid]
        if d and d.at >= live.from - 1 and d.at <= live.to + SETTLE then
            e.dead, e.killedByYou = true, d.mine or nil
            e.diedAt = math.floor((d.at - live.from) * 10 + 0.5) / 10
        end
        if e.dead and (not victim or (e.killedByYou and not victim.killedByYou)) then victim = e end
    end
    recap.outcome = live.diedAt and "died" or victim and "killed" or "fought"
    recap.killer = live.diedAt and recap.deathHits and recap.deathHits[#recap.deathHits].source or nil
    recap.victim = victim and victim.name or nil
end

local function SetInterrupted(recap, stopped)
    recap.interrupted = {}
    for _, s in ipairs(stopped) do
        for i, e in ipairs(recap.enemies) do
            if e.guid == s.guid then recap.interrupted[#recap.interrupted + 1] = { t = s.t, id = s.id, enemy = i } end
        end
    end
end

-- The part of the casts that can be saved
local function SavedCasts(recap, casts, yours)
    local function round(t) return math.floor(t * 10 + 0.5) / 10 end
    recap.myCasts, recap.casts = {}, {}
    for _, c in ipairs(yours) do
        local id = Plain(c.spell)
        if type(id) == "number" then recap.myCasts[#recap.myCasts + 1] = { t = round(c.t), seq = c.seq, spell = id } end
    end
    for _, c in ipairs(casts) do
        local id = c.id or Plain(c.spell)
        if type(id) ~= "number" then id = nil end
        recap.casts[#recap.casts + 1] = { t = round(c.t), seq = c.seq, guid = c.guid, name = c.name,
            kind = c.kind ~= "cast" and c.kind or nil, spell = id, hidden = id == nil or nil,
            school = c.school, crit = c.crit }
    end
end

-- Fills in what can arrive late. Safe to call again.
local function Update(recap)
    local live = ns.live[recap]
    if not live then return end
    if live.diedAt then
        recap.diedAt = math.floor((live.diedAt - live.from) * 10 + 0.5) / 10
        if not recap.deathHits then recap.deathHits, recap.maxHealth = ns.ReadDeath(live.deathID) end
    end
    for _, snap in ipairs(live.snaps) do ns.AttachSnapshot(recap, snap) end
    SetInterrupted(recap, live.stopped)
    SetOutcome(recap, live)
end

local function AddSpells(into, from)
    local byID = {}
    for _, sp in ipairs(into) do byID[sp.id] = sp end
    for _, sp in ipairs(from) do
        local have = byID[sp.id]
        if have then
            have.amount = have.amount + sp.amount
            have.shared, have.deadly = have.shared or sp.shared, have.deadly or sp.deadly
        else
            into[#into + 1] = sp
        end
    end
    table.sort(into, function(a, b) return a.amount > b.amount end)
end

local function FindEnemy(recap, e)
    for _, other in ipairs(recap.enemies) do
        if (e.pet or false) == (other.pet or false) then
            if e.guid and other.guid then
                if e.guid == other.guid then return other end
            elseif e.name == other.name then
                return other
            end
        end
    end
end

-- The recap this fight carries on from, or nil
local function JoinTarget(f, data)
    local last = ns.db.recaps[1]
    local live = last and ns.live[last]
    if not live or live.diedAt or f.from - live.to > JOIN or f.from < live.from then return nil end
    for _, e in ipairs(data.enemies) do
        if not e.pet and FindEnemy(last, e) then return last, live end
    end
end

-- Adds a list of events, skipping those already there
local function AddEvents(into, from, shift)
    local have = {}
    for _, c in ipairs(into) do if c.seq then have[c.seq] = true end end
    for _, c in ipairs(from) do
        if not (c.seq and have[c.seq]) then
            c.t = c.t + shift
            into[#into + 1] = c
        end
    end
end

local function Join(recap, live, f, data, casts, stopped, yours)
    local shift = f.from - live.from
    for _, e in ipairs(data.enemies) do
        local old = FindEnemy(recap, e)
        if old then
            old.total = old.total + e.total
            if e.mine then old.mine = (old.mine or 0) + e.mine end
            if e.dealt then old.dealt = (old.dealt or 0) + e.dealt end
            old.guid, old.class = old.guid or e.guid, old.class or e.class
            AddSpells(old.spells, e.spells)
        else
            recap.enemies[#recap.enemies + 1] = e
        end
    end
    AddSpells(recap.mySpells, data.mySpells)
    recap.mySpellsAll = recap.mySpellsAll or data.mySpellsAll
    recap.interrupts = (recap.interrupts or 0) + data.interrupts
    AddEvents(live.casts, casts, shift)
    AddEvents(live.myCasts, yours, shift)
    for _, s in ipairs(stopped) do
        s.t = s.t + shift
        live.stopped[#live.stopped + 1] = s
    end
    live.snaps[#live.snaps + 1] = f.snap
    live.to = f.to
end

local function Finish(f, data)
    local casts, stopped, yours = ns.CollectCasts(f.from, f.to)
    local cc, ccSeconds = ns.CollectControl(f.from, f.to)
    local recap, live = JoinTarget(f, data)
    if recap then
        Join(recap, live, f, data, casts, stopped, yours)
    else
        recap = { zone = Call(GetRealZoneText), enemies = data.enemies, mySpells = data.mySpells, mySpellsAll = data.mySpellsAll,
            interrupts = data.interrupts, ccCount = 0, ccSeconds = 0 }
        live = { from = f.from, to = f.to, casts = casts, myCasts = yours, stopped = stopped, snaps = { f.snap } }
        ns.live[recap] = live
        Save(recap)
    end
    recap.when = time()
    recap.duration = math.floor(live.to - live.from + 0.5)
    recap.ccCount = recap.ccCount + #cc
    recap.ccSeconds = math.floor((recap.ccSeconds + ccSeconds) * 10 + 0.5) / 10
    local hidden, unattributed = (recap.hidden or 0) + data.hidden, (recap.unattributed or 0) + data.unattributed
    recap.hidden = hidden > 0 and hidden or nil
    recap.unattributed = unattributed > 0 and unattributed or nil
    if f.diedAt then live.diedAt, live.deathID = f.diedAt, f.deathID end
    SavedCasts(recap, live.casts, live.myCasts)
    Update(recap)
    ns.RefreshWindow()
    if ns.db.toast then ns.ShowToast(recap) end
    ns.RequestGear(recap)
    C_Timer.After(SETTLE, function()
        Update(recap)
        ns.RefreshToast(recap)
        ns.RefreshWindow(recap)
    end)
end

-- Reads what a fight added to the meter. Returns data and its session, or nil and why not.
local function Read(f)
    local refs = Sessions(f)
    if #refs == 0 then
        -- the meter named no session for this fight: try its current one, then its newest
        refs[1] = "current"
        refs[2] = ns.LatestSession()
    end
    local best, bestRef, why
    for _, ref in ipairs(refs) do
        local data, problem = ns.ReadNew(ref)
        if data and (not best or (#best.enemies == 0 and #data.enemies > 0)) then best, bestRef = data, ref end
        why = why or problem
    end
    if best then return best, bestRef end
    return nil, why or "no session"
end

local function TryRead(f, attempt, run)
    if f.done or f.run ~= run then return end
    if UnitAffectingCombat("player") then
        return ns.Diag("last meter read", "waiting: back in combat") -- tried again when it ends
    end
    if not ns.MeterAvailable() then
        Note(f, "the game has no damage meter")
        return StopWaiting(f)
    end
    local nextAt = READ_AT[attempt + 1]
    local function retry(why)
        if nextAt then
            ns.Diag("last meter read", why .. " (try " .. attempt .. ")")
            return C_Timer.After(nextAt - READ_AT[attempt], function() TryRead(f, attempt + 1, run) end)
        end
        Note(f, why .. " (gave up after try " .. attempt .. ")")
        StopWaiting(f)
    end
    local data, ref = Read(f)
    if not data then return retry(ref) end
    if #data.enemies == 0 and nextAt and (data.hidden > 0 or attempt < 3) then
        return retry(data.hidden > 0 and "hits still hidden" or "no players yet")
    end
    ns.MarkRead(ref)
    Note(f, string.format("ok (try %d, session %s): %d enemy players, spells from mobs %d, yourself %d, unknown %d, hidden %d; your spells %d, unnamed %d",
        attempt, tostring(ref), #data.enemies, data.mobs, data.own, data.unknown, data.hidden, #data.mySpells, data.unnamed))
    StopWaiting(f)
    if #data.enemies > 0 then Finish(f, data) end
end

-- Starts reading every fight in the queue
local function ReadWaiting()
    for _, f in ipairs(waiting) do
        f.run = f.run + 1
        local run = f.run
        C_Timer.After(READ_AT[1], function() TryRead(f, 1, run) end)
    end
end

local function Trim()
    local old = GetTime() - 10
    if fight then old = math.min(old, fight.from - 10) end
    for _, f in ipairs(waiting) do old = math.min(old, f.from - 10) end
    ns.TrimCasts(old)
    ns.TrimControl(old)
    for guid, d in pairs(deaths) do
        if d.at < old - 20 then deaths[guid] = nil end
    end
end

local function OnCombatEnd(f)
    f.to = GetTime()
    ended = f
    waiting[#waiting + 1] = f
    if #waiting > MAX_WAITING then
        Note(waiting[1], "dropped: too many fights waiting")
        StopWaiting(waiting[1])
    end
    ReadWaiting()
    for _, at in ipairs(SNAP_AT) do
        C_Timer.After(at, function()
            if Latest(f) and not UnitAffectingCombat("player") then ns.TakeSnapshot(f.snap, "after") end
        end)
    end
    C_Timer.After(20, function()
        if Latest(f) then Trim() end
    end)
end

local function OnDeath(guid, attacker)
    if type(guid) ~= "string" or not guid:find("^Player%-") then return end
    local d = deaths[guid] or {}
    if not d.at or GetTime() - d.at > 5 then d = {} end
    d.at = GetTime()
    d.mine = d.mine or (attacker ~= nil and attacker == UnitGUID("player")) or nil
    deaths[guid] = d
    ns.Diag("player deaths readable", "yes")
end

-- The meter says which session it's writing to; 0 is the overall one
local function OnMeterUpdate(id)
    if type(id) ~= "number" or id == 0 then return end
    local f = fight or (ended and GetTime() - ended.to < SETTLE and ended)
    if f and not f.done then f.sessions[id] = true end
end

local ev = CreateFrame("Frame")
ns.RegisterEvents(ev, "PLAYER_LOGIN", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_DEAD", "UNIT_DIED", "PARTY_KILL",
    "DAMAGE_METER_COMBAT_SESSION_UPDATED", "DAMAGE_METER_RESET")
ev:SetScript("OnEvent", function(_, event, a, b)
    if event == "DAMAGE_METER_COMBAT_SESSION_UPDATED" then
        OnMeterUpdate(Plain(b))
    elseif event == "PLAYER_LOGIN" then
        C_Timer.After(1, function()
            if count == 0 and not UnitAffectingCombat("player") then ns.MarkAllRead() end
        end)
    elseif event == "DAMAGE_METER_RESET" then
        ns.ForgetRead()
        if fight then wipe(fight.sessions) end
    elseif event == "PLAYER_REGEN_DISABLED" then
        ns.HoldToast()
        fight = NewFight()
        ns.TakeSnapshot(fight.snap, "start")
    elseif event == "PLAYER_REGEN_ENABLED" then
        local f = fight
        fight = nil
        if f then OnCombatEnd(f) else ReadWaiting() end -- nil after a /reload in combat
        C_Timer.After(3, function()
            if not fight then ns.ReturnToast() end
        end)
    elseif event == "PLAYER_DEAD" then
        if fight then
            fight.diedAt = GetTime()
        elseif ended and GetTime() - ended.to < 2 then
            ended.diedAt = GetTime() -- combat can end just before the death event
        end
    elseif event == "UNIT_DIED" then
        OnDeath(Plain(a))
    elseif event == "PARTY_KILL" then
        OnDeath(Plain(b), Plain(a))
    end
end)
