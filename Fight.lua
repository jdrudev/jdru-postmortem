--[[ Jdru Postmortem: Fight.lua

Follows each fight and builds the recap afterwards. A recap is made only when
an enemy player (or their pet) hit you, or you hit an enemy player.

A fight that starts soon after another with the same enemy joins it, so a rogue
vanishing doesn't split one in two.

The meter can't be read in combat, so ended fights wait in a queue and are read
when you're out of it. Every attempt that ends is noted for /pm diag.

A saved recap:
  when, zone, duration, myLevel (yours as it began), diedAt (seconds in), outcome ("died", "killed" or
  "fought"), killer, killerGUID, victim, duel ("won" or "lost": a duel, its result from chat) and duelWith
  (the enemy's name), withFriend, avenged (Friends.lua)
  enemies = { { name, guid, class, level, race, pet, total, dealt, mine, spells,
                auras, debuffs, gear, dead, killedByYou, diedAt, buffsHidden, seen } }
                seen: no damage either way, but they cast, buffed or healed in the fight
  mySpells, mySpellsAll, hidden, unattributed, interrupts (yours on them)
  myCasts = { { t, seq, spell, guid } } (those not hidden; guid: see Casts.lua)
  casts = { { t, seq, guid, name, kind, spell or hidden = true, school, crit, partial, action, you, bySpell } }
          (theirs, and hits on them: see Casts.lua)
  deathHits = { { id, name, source, amount, overkill, hp, before, guid, class, by ("player", "pet" or "mob"),
              crit, glancing, crushing, absorbed, blocked, resisted, school, dot, ranged, env } } (oldest first), maxHealth
  cc = { { t, dur, type, spell } } (on you), ccSpans = { { from, to, freed } }, ccCount, ccSeconds, interrupted = { { t, id, enemy } }
Hidden spells and CC icons can't be saved: they are in ns.live[recap].
An enemy's buffsHidden: the game hid their buffs at some point in the fight, so a defensive may be missing.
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
    local level = UnitLevel("player") -- as the fight starts: a kill is judged by it, not by your level later
    return { id = count, from = GetTime(), snap = ns.NewSnapshot(), deathID = ns.DeathID(), sessions = {}, run = 0,
        myLevel = type(level) == "number" and level > 0 and level or nil }
end

-- Did you kill this enemy while they were 10+ levels below you? Only by the levels saved
-- with the fight; older fights didn't save yours, so they never count.
function ns.IsLowbieKill(recap, e)
    return e.killedByYou and not e.pet and recap.myLevel and e.level
        and recap.myLevel - e.level >= ns.LOWBIE_GAP or false
end

local function Cluck()
    if ns.db.cluck then ns.Try(PlaySoundFile, ns.CLUCK_SOUND, "Master") end
end

---------------------------------------------------------------------------
-- Rivals: enemies you keep meeting. Saved fights are counted as they are; a fight
-- that drops off the list is added to ns.db.rivals first, by GUID.
---------------------------------------------------------------------------
local RIVALS = { -- fewest fights, most first
    { 10, "Archenemy", "Ability_Creature_Cursed_02" }, { 5, "Nemesis", "Spell_Shadow_DeathScream" },
    { 3, "Grudge", "INV_Misc_Bone_HumanSkull_01" }, { 2, "Rival", "Ability_DualWield" },
}

-- Did this enemy, or their pet, land the blow that killed you? By GUID when the
-- death recap gave one, else by name.
function ns.IsKiller(recap, e)
    if recap.outcome ~= "died" or e.pet then return false end
    if recap.killerGUID and e.guid and recap.killerGUID == e.guid then return true end
    -- else by name, and a pet by whose it can be
    return recap.killer ~= nil and (recap.killer == e.name or ns.PetOwner(recap, recap.killer) == e)
end

-- A win is your killing blow or a duel won, a loss is theirs or their pet's, or a duel lost
local function Tally(recap, e, r)
    r.fights = r.fights + 1
    local duel = recap.duel and recap.duelWith == e.name and recap.duel
    if e.killedByYou or duel == "won" then r.won = r.won + 1 end
    if ns.IsKiller(recap, e) or duel == "lost" then r.lost = r.lost + 1 end
end

---------------------------------------------------------------------------
-- Stats over every fight. Like rivals: saved fights, plus ns.db.stats for the rest.
---------------------------------------------------------------------------
local function AddStats(s, recap)
    local function add(key, n) s[key] = (s[key] or 0) + n end
    local function most(key, n) if n and n > (s[key] or 0) then s[key] = n end end
    local players = 0
    for _, e in ipairs(recap.enemies) do
        if not e.pet then players = players + 1 end
        if e.killedByYou then add("kills", 1) end
        if ns.IsLowbieKill(recap, e) then add("lowKills", 1) end
        add("taken", e.total or 0)
        add("dealt", ns.DamageTo(recap, e))
    end
    local died = recap.outcome == "died"
    local seconds = died and recap.diedAt or recap.duration or 0
    add("fights", 1)
    add("seconds", seconds)
    add("cc", recap.ccSeconds or 0)
    most("longest", seconds)
    if players > 1 then
        add("outnumbered", 1)
        most("worst", players)
    end
    for _, h in ipairs(recap.deathHits or {}) do
        if h.amount and h.amount > (s.hit and s.hit.amount or 0) then s.hit = { id = h.id, name = h.name, amount = h.amount } end
        if h.overkill and h.overkill > (s.over and s.over.amount or 0) then s.over = { id = h.id, name = h.name, amount = h.overkill } end
    end
    -- duels count here, never as kills or deaths (so not towards your title)
    if recap.duel == "won" then add("duelsWon", 1) elseif recap.duel == "lost" then add("duelsLost", 1) end
    if not died then return end
    add("deaths", 1)
    if seconds > 0 and (not s.quickest or seconds < s.quickest) then s.quickest = seconds end
    s.zones, s.classes = s.zones or {}, s.classes or {}
    if recap.zone then s.zones[recap.zone] = (s.zones[recap.zone] or 0) + 1 end
    for _, e in ipairs(recap.enemies) do
        if e.class and ns.IsKiller(recap, e) then
            s.classes[e.class] = (s.classes[e.class] or 0) + 1
            break
        end
    end
end

-- The fights to list: the made-up ones while they're up, else those saved
function ns.Fights() return ns.samples or ns.db.recaps end

-- real: your saved fights even while made-up ones are showing (the title friends see)
function ns.Stats(real)
    local sample = ns.samples and not real
    local s = not sample and ns.db.stats and CopyTable(ns.db.stats) or {}
    for _, recap in ipairs(sample and ns.samples or ns.db.recaps) do AddStats(s, recap) end
    return s
end

-- The rival who has killed you most, then fought you most: enemy, title, record
function ns.Nemesis()
    local best, title, record
    local function try(e)
        local t, _, r = ns.Rival(e)
        if t and (not record or r.lost > record.lost or (r.lost == record.lost and r.fights > record.fights)) then
            best, title, record = e, t, r
        end
    end
    for _, recap in ipairs(ns.Fights()) do
        for _, e in ipairs(recap.enemies) do try(e) end
    end
    if not ns.samples then
        for guid, r in pairs(ns.db.rivals) do
            if r.name then try({ guid = guid, name = r.name, class = r.class }) end
        end
    end
    return best, title, record
end

local function Save(recap)
    local list, rivals = ns.db.recaps, ns.db.rivals
    ns.samples = nil
    table.insert(list, 1, recap)
    while #list > ns.db.keep do
        local old = table.remove(list)
        ns.db.stats = ns.db.stats or {}
        AddStats(ns.db.stats, old)
        for _, e in ipairs(old.enemies) do
            if e.guid and not e.pet then
                rivals[e.guid] = rivals[e.guid] or { fights = 0, won = 0, lost = 0 }
                rivals[e.guid].name, rivals[e.guid].class = e.name, e.class
                Tally(old, e, rivals[e.guid])
            end
        end
    end
end

-- An enemy's title, icon and { fights, won, lost }, or nil if you've met once
function ns.Rival(e)
    local r = e.record -- the made-up fight's
    if not r then
        if e.pet or not e.guid then return nil end
        local past = ns.db.rivals[e.guid]
        r = { fights = past and past.fights or 0, won = past and past.won or 0, lost = past and past.lost or 0 }
        for _, recap in ipairs(ns.db.recaps) do
            for _, other in ipairs(recap.enemies) do
                if other.guid == e.guid and not other.pet then Tally(recap, other, r) end
            end
        end
    end
    for _, t in ipairs(RIVALS) do
        if r.fights >= t[1] then return t[2], "Interface\\Icons\\" .. t[3], r end
    end
end

-- A rival's icon to put after their name, or ""
function ns.RivalIconText(e)
    local _, icon = ns.Rival(e)
    return icon and " |T" .. icon .. ":14:14:0:0:64:64:5:59:5:59|t" or ""
end

function ns.AddRivalLines(title, r)
    GameTooltip:AddLine(title, 1, 0.3, 0.3)
    GameTooltip:AddLine(string.format("%d fights: |cff50ff50%d won|r, |cffff5050%d lost|r", r.fights, r.won, r.lost), 1, 1, 1)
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
    local last = live.diedAt and recap.deathHits and recap.deathHits[#recap.deathHits]
    recap.killer = last and last.source or nil
    recap.killerGUID = last and last.guid or nil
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
local function SavedCasts(recap, casts, yours, cc, ccSpans)
    local function round(t) return math.floor(t * 10 + 0.5) / 10 end
    recap.myCasts, recap.casts, recap.cc, recap.ccSpans = {}, {}, {}, {}
    for _, c in ipairs(cc) do
        recap.cc[#recap.cc + 1] = { t = round(c.t), dur = c.dur and round(c.dur) or nil, type = c.type, spell = c.spell }
    end
    for _, s in ipairs(ccSpans) do
        recap.ccSpans[#recap.ccSpans + 1] = { from = round(s.from), to = round(s.to), freed = s.freed }
    end
    for _, c in ipairs(yours) do
        local id = Plain(c.spell)
        if type(id) == "number" then recap.myCasts[#recap.myCasts + 1] = { t = round(c.t), seq = c.seq, spell = id, guid = c.guid } end
    end
    for _, c in ipairs(casts) do
        local id = c.id or Plain(c.spell)
        if type(id) ~= "number" then id = nil end
        recap.casts[#recap.casts + 1] = { t = round(c.t), seq = c.seq, guid = c.guid, name = c.name,
            kind = c.kind ~= "cast" and c.kind or nil, spell = id, hidden = id == nil or nil,
            school = c.school, crit = c.crit, partial = c.partial, action = c.action, you = c.you, bySpell = c.bySpell }
    end
end

-- Adds one fight's buff reads to those of the fights joined before it
local function AddBuffReads(into, from)
    for guid, n in pairs(from) do
        local have = into[guid] or { read = 0, hidden = 0 }
        into[guid] = have
        have.read, have.hidden = have.read + n.read, have.hidden + n.hidden
    end
end

-- Enemy players who cast, buffed or healed in the fight but did no damage either way,
-- such as a healer keeping your attacker up. Only outside instances: a battleground
-- has dozens of nameplates. Each needs a few things seen, and only the busiest count.
local SEEN_KINDS = { cast = true, channel = true, stopped = true, buff = true, heal = true, debuff = true }
local SEEN_MIN, SEEN_MAX = 2, 4
local function AddSeen(recap, live)
    if live.seenAdded then return end
    live.seenAdded = true
    if Call(IsInInstance) then return end
    local have, count, names = {}, {}, {}
    for _, e in ipairs(recap.enemies) do
        if e.guid then have[e.guid] = true end
        if e.name then have[e.name] = true end
    end
    for _, c in ipairs(live.casts or {}) do
        local guid, name = c.guid, Plain(c.name)
        if SEEN_KINDS[c.kind] and type(guid) == "string" and guid:find("^Player%-") and type(name) == "string"
            and not have[guid] and not have[name] then
            count[guid] = (count[guid] or 0) + 1
            names[guid] = name
        end
    end
    local busy = {}
    for guid, n in pairs(count) do
        if n >= SEEN_MIN then busy[#busy + 1] = guid end
    end
    table.sort(busy, function(a, b) return count[a] > count[b] end)
    for i = 1, math.min(#busy, SEEN_MAX) do
        local guid = busy[i]
        local class = ns.PlayerByGUID and ns.PlayerByGUID(guid)
        recap.enemies[#recap.enemies + 1] = { name = names[guid], guid = guid, class = class, seen = true, spells = {}, total = 0 }
    end
end

-- A duel's result, from chat (Meter.lua), on the enemy it was with
local function SetDuel(recap, live)
    if recap.duel then return end
    local won, opponent = ns.DuelResult(live.from - 5)
    if won == nil then return end
    local short = ns.ShortName(opponent)
    for _, e in ipairs(recap.enemies) do
        if not e.pet and ns.ShortName(e.name) == short then
            recap.duel, recap.duelWith = won and "won" or "lost", e.name
            return
        end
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
    AddSeen(recap, live)
    SetDuel(recap, live)
    for _, snap in ipairs(live.snaps) do ns.AttachSnapshot(recap, snap) end
    for _, e in ipairs(recap.enemies) do
        local n = e.guid and not e.pet and live.buffReads and live.buffReads[e.guid]
        if n and n.hidden > 0 then e.buffsHidden = true end
    end
    SetInterrupted(recap, live.stopped)
    SetOutcome(recap, live)
    ns.MarkSocial(recap) -- a friend in your group, or a friend's killer killed (Friends.lua)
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

-- Adds what one meter read found to another, or to a recap
local function AddDamage(into, data)
    for _, e in ipairs(data.enemies) do
        local old = FindEnemy(into, e)
        if old then
            old.total = old.total + e.total
            if e.mine then old.mine = (old.mine or 0) + e.mine end
            if e.dealt then old.dealt = (old.dealt or 0) + e.dealt end
            old.guid, old.class = old.guid or e.guid, old.class or e.class
            AddSpells(old.spells, e.spells)
        else
            into.enemies[#into.enemies + 1] = e
        end
    end
    AddSpells(into.mySpells, data.mySpells)
    into.mySpellsAll = into.mySpellsAll or data.mySpellsAll
    into.interrupts = (into.interrupts or 0) + data.interrupts
end

local function Join(recap, live, f, data, casts, stopped, yours)
    local shift = f.from - live.from
    AddDamage(recap, data)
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
    local cc, ccSeconds, ccSpans = ns.CollectControl(f.from, f.to)
    local reads = ns.CollectBuffReads(f.from, f.to)
    local recap, live = JoinTarget(f, data)
    if recap then
        Join(recap, live, f, data, casts, stopped, yours)
        live.buffReads = live.buffReads or {}
        AddBuffReads(live.buffReads, reads)
    else
        recap = { zone = Call(GetRealZoneText), enemies = data.enemies, mySpells = data.mySpells, mySpellsAll = data.mySpellsAll,
            interrupts = data.interrupts, ccCount = 0, ccSeconds = 0, myLevel = f.myLevel }
        live = { from = f.from, to = f.to, casts = casts, myCasts = yours, stopped = stopped, snaps = { f.snap }, buffReads = reads }
        ns.live[recap] = live
        Save(recap)
    end
    recap.when = time()
    recap.duration = math.floor(live.to - live.from + 0.5)
    recap.ccCount = recap.ccCount + #cc
    live.cc, live.ccSpans = live.cc or {}, live.ccSpans or {}
    local shift = f.from - live.from
    for _, c in ipairs(cc) do
        c.t = c.t + shift
        live.cc[#live.cc + 1] = c
    end
    for _, s in ipairs(ccSpans) do
        s.from, s.to = s.from + shift, s.to + shift
        live.ccSpans[#live.ccSpans + 1] = s
    end
    recap.ccSeconds = math.floor((recap.ccSeconds + ccSeconds) * 10 + 0.5) / 10
    local hidden, unattributed = (recap.hidden or 0) + data.hidden, (recap.unattributed or 0) + data.unattributed
    recap.hidden = hidden > 0 and hidden or nil
    recap.unattributed = unattributed > 0 and unattributed or nil
    if f.diedAt then live.diedAt, live.deathID = f.diedAt, f.deathID end
    SavedCasts(recap, live.casts, live.myCasts, live.cc, live.ccSpans)
    Update(recap)
    ns.RefreshWindow()
    if ns.db.toast then ns.ShowToast(recap) end
    ns.TellFriends(recap) -- if a player killed you (Friends.lua)
    ns.RequestGear(recap)
    C_Timer.After(SETTLE, function()
        Update(recap)
        ns.RefreshToast(recap)
        ns.RefreshWindow(recap)
        ns.TellFriends(recap) -- the killer may only be known now
    end)
end

-- A duel's result came after its fight was built: put it on the fight (Meter.lua)
function ns.DuelEnded()
    local recap = ns.db and ns.db.recaps[1]
    if not (recap and ns.live[recap]) or recap.duel then return end
    SetDuel(recap, ns.live[recap])
    if recap.duel then
        ns.RefreshToast(recap)
        ns.RefreshWindow(recap)
    end
end

-- Reads what a fight added to the meter. The game can split one fight into several
-- sessions, so all with enemy players count. Returns data, its sessions (oldest first)
-- and whether some are still hidden, or nil and why not.
local function Read(f)
    local refs = Sessions(f)
    local guess = #refs == 0
    if guess then
        -- the meter named no session for this fight: try its current one, then its newest
        refs[1] = "current"
        refs[2] = ns.LatestSession()
    end
    local out, used, spare, spareRef, why, pending = nil, {}, nil, nil, nil, false
    for i = guess and 1 or #refs, guess and #refs or 1, guess and 1 or -1 do -- oldest first
        local ref = refs[i]
        local data, problem = ns.ReadNew(ref)
        why = why or problem
        if problem == "still hidden" or (data and data.hidden > 0 and #data.enemies == 0) then pending = true end
        if data and #data.enemies > 0 then
            local copy = false -- the same amounts under another ID
            for _, other in ipairs(used) do copy = copy or ns.SameRead(ref, other) end
            if not copy then
                used[#used + 1] = ref
                if out then
                    AddDamage(out, data)
                    for _, k in ipairs({ "hidden", "unattributed", "mobs", "own", "unknown", "unnamed" }) do out[k] = out[k] + data[k] end
                else
                    out = data
                end
            end
            if guess then break end
        elseif data and not spare then
            spare, spareRef = data, ref
        end
    end
    if out then
        for _, e in ipairs(out.enemies) do table.sort(e.spells, function(a, b) return a.amount > b.amount end) end
        table.sort(out.enemies, function(a, b)
            if a.total ~= b.total then return a.total > b.total end
            return (a.dealt or 0) > (b.dealt or 0)
        end)
        return out, used, pending and not guess
    end
    if spare then return spare, { spareRef } end
    return nil, why or "no session"
end

local function TryRead(f, attempt, run)
    if f.done or f.run ~= run then return end
    if UnitAffectingCombat("player") then
        return ns.Diag("last meter read", "waiting: back in combat") -- tried again when it ends
    end
    local state = ns.MeterState()
    if state ~= "on" then
        Note(f, state == "off" and "the damage meter is off" or "the game has no damage meter")
        StopWaiting(f)
        -- an enemy player was seen, so say why there's nothing to show
        local casts = ns.CollectCasts(f.from, f.to)
        for _, c in ipairs(casts) do
            if c.guid then return ns.ShowMeterToast(state) end
        end
        return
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
    local data, refs, pending = Read(f)
    if not data then return retry(refs) end
    if pending and nextAt then return retry("part of it still hidden") end
    if #data.enemies == 0 and nextAt and (data.hidden > 0 or attempt < 3) then
        return retry(data.hidden > 0 and "hits still hidden" or "no players yet")
    end
    for _, ref in ipairs(refs) do ns.MarkRead(ref) end
    ns.ProbeMeter(refs) -- what more the meter has, for /pm diag (Meter.lua)
    for i, ref in ipairs(refs) do refs[i] = tostring(ref) end
    Note(f, string.format("ok (try %d, session %s): %d enemy players, spells from mobs %d, yourself %d, unknown %d, hidden %d; your spells %d, unnamed %d",
        attempt, table.concat(refs, "+"), #data.enemies, data.mobs, data.own, data.unknown, data.hidden, #data.mySpells, data.unnamed))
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
    -- your killing blow on someone 10+ levels below you, by both levels as the fight began
    local f = fight or (ended and GetTime() - ended.to < 2 and ended)
    if d.mine and not d.clucked and f and f.myLevel then
        local level = ns.LevelOf(f.snap, guid)
        if level and f.myLevel - level >= ns.LOWBIE_GAP then
            d.clucked = true
            Cluck()
        end
    end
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
        C_Timer.After(3, function()
            local state = ns.MeterState()
            if state == "off" then
                ns.Print("needs the game's damage meter, which is off. Type /pm meter to turn it on.")
            elseif state == "missing" then
                ns.Print("this game has no damage meter, so fights can't be recorded.")
            end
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
