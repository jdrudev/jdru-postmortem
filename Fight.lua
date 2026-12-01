--[[ Jdru Postmortem: Fight.lua

Follows each fight and builds the recap afterwards. A recap is made only when
an enemy player (or their pet) hit you, or you hit an enemy player.

A saved recap:
  when, zone, duration, outcome ("died", "killed" or "fought"), killer, victim
  enemies = { { name, guid, class, level, race, pet, total, dealt, spells,
                auras, debuffs, gear, dead, killedByYou } }
  mySpells, hidden, unattributed, interrupts (yours on them)
  deathHits (oldest first), maxHealth
  ccCount, ccSeconds, interrupted = { { t, id, enemy } }
Casts, CC icons and log lines can't be saved: they are in ns.live[recap].
]]

local _, ns = ...

local Plain, Call = ns.Plain, ns.Call
local READ_AT = { 0.4, 1, 2, 4, 8 }  -- seconds after combat to try the meter
local SNAP_AT = { 0, 0.5, 1, 2, 4 }  -- seconds after combat to read buffs
local SETTLE = 5                     -- seconds for late deaths and buffs to arrive

local fight         -- the fight going on, nil out of combat
local ended         -- the last fight that ended
local count = 0     -- fights so far
local lastSession   -- the meter session the last recap used
local deaths = {}   -- guid -> { at, mine }: recent player deaths

local function Latest(f) return f.id == count end

local function NewFight()
    count = count + 1
    return { id = count, from = GetTime(), snap = ns.NewSnapshot(), deathID = ns.DeathID(), before = ns.LatestSession() }
end

local function Save(recap)
    local list = ns.db.recaps
    table.insert(list, 1, recap)
    while #list > ns.db.keep do table.remove(list) end
end

-- Who died, and how it ended for you
local function SetOutcome(recap, f)
    local victim
    for _, e in ipairs(recap.enemies) do
        local d = e.guid and deaths[e.guid]
        if d and d.at >= f.from - 1 and d.at <= f.to + SETTLE then
            e.dead, e.killedByYou = true, d.mine or nil
            if not victim or (d.mine and not victim.killedByYou) then victim = e end
        end
    end
    recap.outcome = f.died and "died" or victim and "killed" or "fought"
    recap.killer = f.died and recap.deathHits and recap.deathHits[#recap.deathHits].source or nil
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

local function Finish(f, data)
    local recap = {
        when = time(), zone = Call(GetRealZoneText), duration = math.floor(f.to - f.from + 0.5),
        enemies = data.enemies, mySpells = data.mySpells, interrupts = data.interrupts,
        hidden = data.hidden > 0 and data.hidden or nil,
        unattributed = data.unattributed > 0 and data.unattributed or nil,
    }
    local casts, stopped = ns.CollectCasts(f.from, f.to)
    local cc, ccSeconds = ns.CollectControl(f.from, f.to)
    recap.ccCount, recap.ccSeconds = #cc, math.floor(ccSeconds * 10 + 0.5) / 10
    ns.live[recap] = { casts = casts, cc = cc, log = {} }

    local function Update()
        if f.died and not recap.deathHits then recap.deathHits, recap.maxHealth = ns.ReadDeath(f.deathID) end
        ns.AttachSnapshot(recap, f.snap)
        SetInterrupted(recap, stopped)
        SetOutcome(recap, f)
    end
    Update()
    Save(recap)
    ns.RefreshWindow()
    if ns.db.toast then ns.ShowToast(recap) end
    ns.RequestGear(recap)
    C_Timer.After(SETTLE, function()
        Update()
        ns.RefreshToast(recap)
        ns.RefreshWindow(recap)
    end)
end

local function TryRead(f, attempt)
    if f.done or not Latest(f) or UnitAffectingCombat("player") then return end
    local nextAt = READ_AT[attempt + 1]
    local function retry(why)
        ns.Diag("last meter read", why .. " (try " .. attempt .. ")")
        if nextAt then C_Timer.After(nextAt - READ_AT[attempt], function() TryRead(f, attempt + 1) end) end
    end
    if not ns.MeterAvailable() then return ns.Diag("last meter read", "the game has no damage meter") end
    local id = ns.LatestSession()
    if not id or id == lastSession then return retry("no new session") end
    -- The session may have been open before the fight, but a new one may also just be slow
    if id == f.before and attempt < 3 then return retry("no new session") end
    local data = ns.ReadMeter(id)
    if not data then return retry("still hidden") end
    if #data.enemies == 0 and data.hidden > 0 and nextAt then return retry("hits still hidden") end
    f.done = true
    lastSession = id
    ns.Diag("last meter read", string.format("ok (try %d): %d enemy players, %d hidden hits, place: %s",
        attempt, #data.enemies, data.hidden, tostring(Plain((select(2, IsInInstance()))))))
    if #data.enemies > 0 then Finish(f, data) end
end

local function Trim()
    local old = GetTime() - 10
    if fight then old = math.min(old, fight.from - 10) end
    ns.TrimCasts(old)
    ns.TrimControl(old)
    for guid, d in pairs(deaths) do
        if d.at < old - 20 then deaths[guid] = nil end
    end
end

local function OnCombatEnd(f)
    f.to = GetTime()
    ended = f
    C_Timer.After(READ_AT[1], function() TryRead(f, 1) end)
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

local ev = CreateFrame("Frame")
ns.RegisterEvents(ev, "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_DEAD", "UNIT_DIED", "PARTY_KILL")
ev:SetScript("OnEvent", function(_, event, a, b)
    if event == "PLAYER_REGEN_DISABLED" then
        fight = NewFight()
        ns.TakeSnapshot(fight.snap, "start")
    elseif event == "PLAYER_REGEN_ENABLED" then
        local f = fight
        fight = nil
        if f then OnCombatEnd(f) end -- nil after a /reload in combat
    elseif event == "PLAYER_DEAD" then
        if fight then
            fight.died = true
        elseif ended and GetTime() - ended.to < 2 then
            ended.died = true -- combat can end just before the death event
        end
    elseif event == "UNIT_DIED" then
        OnDeath(Plain(a))
    elseif event == "PARTY_KILL" then
        OnDeath(Plain(b), Plain(a))
    end
end)
